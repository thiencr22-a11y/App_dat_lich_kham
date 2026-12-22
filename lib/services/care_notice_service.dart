import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/health_visit_record.dart';

class CareNotice {
  final String id;
  final String type;
  final String title;
  final String message;
  final DateTime createdAt;

  const CareNotice(
    this.id,
    this.type,
    this.title,
    this.message,
    this.createdAt,
  );

  Map<String, dynamic> toData(Set<String> readIds) => {
    'type': type,
    'title': title,
    'message': message,
    'createdAt': createdAt,
    'isRead': readIds.contains(id),
  };
}

/// Builds in-app notices from current clinic data while the app is open.
class CareNoticeService {
  const CareNoticeService();

  static String _key(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  static DateTime _time(Object? value, DateTime fallback) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return fallback;
  }

  static List<CareNotice> build({
    required List<Map<String, dynamic>> appointments,
    required List<Map<String, dynamic>> records,
    required List<Map<String, dynamic>> promotions,
    required DateTime now,
  }) {
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final notices = <String, CareNotice>{};
    for (final appointment in appointments) {
      final id = appointment['_id']?.toString() ?? '';
      if (id.isEmpty ||
          appointment['status'] != 'Đã xác nhận' ||
          appointment['dateKey'] != _key(tomorrow)) {
        continue;
      }
      final key = 'reminder_${id}_${_key(tomorrow)}';
      notices[key] = CareNotice(
        key,
        'appointment_reminder',
        'Nhắc lịch khám ngày mai',
        'Bạn có lịch khám lúc ${appointment['time'] ?? ''} ngày ${_key(tomorrow)}. Xem chi tiết trong Lịch khám.',
        today,
      );
    }
    for (final record in records) {
      final id = record['_id']?.toString() ?? '';
      if (id.isEmpty) continue;
      final created = _time(
        record['createdAt'],
        HealthVisitRecord.parseVisitDate(record['dateKey']?.toString() ?? '') ??
            DateTime(1),
      );
      if (!created.isBefore(today.subtract(const Duration(days: 30))) &&
          !created.isAfter(now)) {
        final resultKey = 'result_$id';
        notices[resultKey] = CareNotice(
          resultKey,
          'visit_result',
          'Kết quả khám đã có',
          'Phiếu khám đã được cập nhật. Mở Hồ sơ sức khỏe để xem.',
          created,
        );
      }
      final followUp = HealthVisitRecord.parseVisitDate(
        record['followUpDate']?.toString() ?? '',
      );
      if (followUp != null && _key(followUp) == _key(tomorrow)) {
        final key = 'followup_${id}_${_key(tomorrow)}';
        notices[key] = CareNotice(
          key,
          'followup_reminder',
          'Nhắc lịch tái khám',
          'Phiếu khám có ngày tái khám ${_key(tomorrow)}. Vui lòng liên hệ phòng khám để xác nhận.',
          today,
        );
      }
    }
    for (final promotion in promotions) {
      final id = promotion['_id']?.toString() ?? '';
      final start = _time(promotion['startsAt'], DateTime(9999));
      final end = _time(promotion['endsAt'], DateTime(1));
      final limit = (promotion['usageLimit'] as num?)?.toInt() ?? 0;
      final used = (promotion['usedCount'] as num?)?.toInt() ?? 0;
      if (id.isEmpty ||
          promotion['isActive'] != true ||
          now.isBefore(start) ||
          now.isAfter(end) ||
          (limit > 0 && used >= limit)) {
        continue;
      }
      final key = 'promo_$id';
      notices[key] = CareNotice(
        key,
        'promotion',
        'Ưu đãi MEDORA',
        '${promotion['name'] ?? 'Chương trình ưu đãi'} · Mã ${promotion['code'] ?? id}. Xem điều kiện khi đặt lịch.',
        start,
      );
    }
    return notices.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  Stream<List<CareNotice>> watch(String uid) {
    final db = FirebaseFirestore.instance;
    final latest = <String, List<Map<String, dynamic>>>{};
    final subscriptions = <StreamSubscription<dynamic>>[];
    Timer? timer;
    late final StreamController<List<CareNotice>> controller;
    void emit() {
      if (controller.isClosed) return;
      controller.add(
        build(
          appointments: [...?latest['appointments'], ...?latest['enterprise']],
          records: [...?latest['records'], ...?latest['enterpriseRecords']],
          promotions: latest['promotions'] ?? [],
          now: DateTime.now(),
        ),
      );
    }

    List<Map<String, dynamic>> rows(
      QuerySnapshot<Map<String, dynamic>> snapshot,
    ) => snapshot.docs.map((doc) => {...doc.data(), '_id': doc.id}).toList();
    void listen(String name, Query<Map<String, dynamic>> query) {
      subscriptions.add(
        query.snapshots().listen(
          (snapshot) {
            latest[name] = rows(snapshot);
            emit();
            if (name == 'enterprise') {
              final ids = snapshot.docs.map((doc) => doc.id).toList();
              Future.wait(
                    ids.map(
                      (id) => db.collection('visit_records').doc(id).get(),
                    ),
                  )
                  .then((records) {
                    latest['enterpriseRecords'] = [
                      for (final record in records)
                        if (record.exists)
                          {...?record.data(), '_id': record.id},
                    ];
                    emit();
                  })
                  .catchError((Object _) {});
            }
          },
          onError: (Object _) {
            latest[name] = [];
            emit();
          },
        ),
      );
    }

    controller = StreamController<List<CareNotice>>(
      onListen: () {
        listen(
          'appointments',
          db.collection('appointments').where('patientId', isEqualTo: uid),
        );
        listen(
          'enterprise',
          db.collection('appointments').where('bookedBy', isEqualTo: uid),
        );
        listen(
          'records',
          db.collection('visit_records').where('patientId', isEqualTo: uid),
        );
        listen(
          'promotions',
          db.collection('promotions').where('isActive', isEqualTo: true),
        );
        timer = Timer.periodic(const Duration(minutes: 15), (_) => emit());
      },
      onCancel: () async {
        timer?.cancel();
        await Future.wait(
          subscriptions.map((subscription) => subscription.cancel()),
        );
      },
    );
    return controller.stream;
  }

  static Set<String> readIds(Map<String, dynamic>? user) =>
      (user?['careNoticeReadIds'] is List
              ? user!['careNoticeReadIds'] as List
              : const [])
          .whereType<String>()
          .toSet();

  Future<void> markRead(String uid, Iterable<String> ids) async {
    final db = FirebaseFirestore.instance;
    final ref = db.collection('users').doc(uid);
    await db.runTransaction((transaction) async {
      final doc = await transaction.get(ref);
      final previous = readIds(doc.data()).toList();
      for (final id in ids) {
        previous.remove(id);
        previous.add(id);
      }
      transaction.set(ref, {
        'careNoticeReadIds': previous.length > 300
            ? previous.sublist(previous.length - 300)
            : previous,
      }, SetOptions(merge: true));
    });
  }
}
