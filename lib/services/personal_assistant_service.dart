import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'clinic_assistant_service.dart';

enum PersonalTopic { appointments, health, family, account, notifications }

/// Formats the signed-in patient's own application views locally.
class PersonalAssistantService {
  const PersonalAssistantService();

  static PersonalTopic? topic(String question, ClinicAssistantIntent intent) {
    final text = const ClinicAssistantService().normalizeMessage(question);
    if ([
      'lich su kham',
      'ket qua kham',
      'ho so suc khoe',
      'don thuoc cua toi',
      'ket qua cua toi',
      'ho so kham cua toi',
    ].any(text.contains)) {
      return PersonalTopic.health;
    }
    if ([
      'nguoi than cua toi',
      'ho so nguoi than',
      'danh sach nguoi than',
    ].any(text.contains)) {
      return PersonalTopic.family;
    }
    if (intent == ClinicAssistantIntent.appointmentStatus) {
      return PersonalTopic.appointments;
    }
    if (intent == ClinicAssistantIntent.notifications) {
      return PersonalTopic.notifications;
    }
    if (intent == ClinicAssistantIntent.account &&
        ['thong tin', 'cua toi', 'ho so'].any(text.contains)) {
      return PersonalTopic.account;
    }
    return null;
  }

  Future<String> reply(PersonalTopic topic) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return 'Bạn cần đăng nhập để xem thông tin tài khoản.';
    final db = FirebaseFirestore.instance;
    if (topic == PersonalTopic.account) {
      final doc = await db.collection('users').doc(uid).get();
      final data = doc.data();
      if (data == null) return 'Chưa có hồ sơ tài khoản.';
      return 'Hồ sơ tài khoản\n'
          'Họ tên · ${data['displayName'] ?? data['fullName'] ?? 'Chưa cập nhật'}\n'
          'Email · ${data['email'] ?? 'Chưa cập nhật'}\n'
          'Điện thoại · ${data['phone'] ?? 'Chưa cập nhật'}';
    }
    final collection = switch (topic) {
      PersonalTopic.appointments => 'appointments',
      PersonalTopic.health => 'visit_records',
      PersonalTopic.family => 'patient_profiles',
      PersonalTopic.notifications => 'notifications',
      PersonalTopic.account => throw StateError('Unexpected topic'),
    };
    final field = switch (topic) {
      PersonalTopic.appointments || PersonalTopic.health => 'patientId',
      PersonalTopic.family => 'ownerId',
      PersonalTopic.notifications => 'userId',
      PersonalTopic.account => throw StateError('Unexpected topic'),
    };
    final snapshot = await db
        .collection(collection)
        .where(field, isEqualTo: uid)
        .get()
        .timeout(const Duration(seconds: 15));
    if (snapshot.docs.isEmpty) return 'Hiện chưa có dữ liệu cho mục này.';
    final rows = snapshot.docs.map((doc) => doc.data()).toList()
      ..sort((a, b) => _date(b).compareTo(_date(a)));
    final lines = rows
        .take(10)
        .map((data) {
          String value(String key) => data[key]?.toString().trim() ?? '';
          return switch (topic) {
            PersonalTopic.appointments =>
              '${value('dateKey').isNotEmpty ? value('dateKey') : value('date')} · ${value('time')} · ${value('specialty')} · ${value('doctorName')} · ${value('status')} · ${value('patientName')}',
            PersonalTopic.health =>
              '${value('dateKey').isNotEmpty ? value('dateKey') : value('date')} · ${value('patientName')} · ${value('specialty')} · ${value('doctorName')}\n'
                  'Lý do khám · ${value('chiefComplaint')}\n'
                  'Ghi nhận · ${value('symptoms')}\n'
                  'Chẩn đoán đã ghi · ${value('diagnosis')}\n'
                  'Kết luận · ${value('conclusion')}\n'
                  'Chỉ định đã ghi · ${value('treatmentPlan')}\n'
                  'Đơn thuốc đã ghi · ${value('prescription')}\n'
                  'Tái khám · ${value('followUpDate')}',
            PersonalTopic.family =>
              '${value('fullName')} · ${value('relationship')}',
            PersonalTopic.notifications =>
              '${value('title')} · ${value('body').isNotEmpty ? value('body') : value('message')}',
            PersonalTopic.account => '',
          };
        })
        .join('\n\n');
    final countNote = rows.length > 10
        ? '\nHiển thị 10 mục gần nhất trong ${rows.length} mục.'
        : '';
    return 'Thông tin trong tài khoản của bạn\n$lines$countNote\n\n'
        'Mở các mục Lịch khám, Hồ sơ hoặc Thông báo để xem chi tiết đầy đủ.';
  }

  String _date(Map<String, dynamic> data) {
    final created = data['createdAt'];
    return data['dateKey']?.toString() ??
        (created is Timestamp ? created.toDate().toIso8601String() : '');
  }
}
