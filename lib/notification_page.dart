import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'models/notification_preferences.dart';
import 'services/care_notice_service.dart';
import 'widgets/notification_settings_dialog.dart';

const Color _notificationPrimary = Color(0xFF087F8C);

/// Trung tâm thông báo trong ứng dụng bệnh nhân.
/// Thông báo được đọc trực tiếp từ Firestore và cập nhật theo thời gian thực.
class NotificationPage extends StatefulWidget {
  final String userId;
  final List<CareNotice> careNotices;
  final Set<String> careReadIds;

  const NotificationPage({
    super.key,
    required this.userId,
    this.careNotices = const [],
    this.careReadIds = const {},
  });

  @override
  State<NotificationPage> createState() => _NotificationPageState();
}

class _NotificationPageState extends State<NotificationPage> {
  Query<Map<String, dynamic>> get _notificationsQuery => FirebaseFirestore
      .instance
      .collection('notifications')
      .where('userId', isEqualTo: widget.userId)
      .limit(100);

  Future<void> _markAsRead(
    DocumentReference<Map<String, dynamic>> reference,
    Map<String, dynamic> data,
  ) async {
    if (data['isRead'] == true) return;

    try {
      await reference.update({
        'isRead': true,
        'readAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Không thể cập nhật thông báo: ${error.message ?? error.code}',
          ),
        ),
      );
    }
  }

  Future<void> _markAllAsRead(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> documents,
  ) async {
    final unread = documents
        .where((document) => document.data()['isRead'] != true)
        .toList();
    if (unread.isEmpty) return;

    try {
      final batch = FirebaseFirestore.instance.batch();
      for (final document in unread) {
        batch.update(document.reference, {
          'isRead': true,
          'readAt': FieldValue.serverTimestamp(),
        });
      }
      await batch.commit();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đã đánh dấu tất cả là đã đọc.')),
      );
    } on FirebaseException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Không thể cập nhật thông báo: ${error.message ?? error.code}',
          ),
        ),
      );
    }
  }

  Future<void> _markCareRead(Iterable<String> ids) async {
    try {
      await const CareNoticeService().markRead(widget.userId, ids);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Chưa lưu được trạng thái đã đọc.')),
        );
      }
    }
  }

  Future<void> _markEverythingRead(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> documents,
  ) async {
    await _markAllAsRead(documents);
    if (!mounted) return;
    await _markCareRead(widget.careNotices.map((notice) => notice.id));
  }

  DateTime _createdAt(Map<String, dynamic> data) {
    final value = data['createdAt'];
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return DateTime.fromMillisecondsSinceEpoch(0);
  }

  String _formatCreatedAt(Map<String, dynamic> data) {
    final value = data['createdAt'];
    if (value is! Timestamp && value is! DateTime) return 'Vừa cập nhật';
    final date = (value is Timestamp ? value.toDate() : value as DateTime)
        .toLocal();
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return '$hour:$minute · $day/$month/${date.year}';
  }

  IconData _iconFor(Map<String, dynamic> data) {
    final type = data['type']?.toString() ?? '';
    if (type == 'appointment_reminder' || type == 'followup_reminder') {
      return Icons.alarm_rounded;
    }
    if (type == 'visit_result') return Icons.medical_information_outlined;
    if (type == 'promotion') return Icons.local_offer_outlined;
    final status = data['appointmentStatus']?.toString() ?? '';

    if (type == 'booking_created') return Icons.event_available_rounded;
    switch (status) {
      case 'Đã xác nhận':
        return Icons.check_circle_rounded;
      case 'Đã hủy':
      case 'Từ chối':
        return Icons.event_busy_rounded;
      case 'Đã khám':
        return Icons.task_alt_rounded;
      default:
        return Icons.notifications_active_rounded;
    }
  }

  Color _colorFor(Map<String, dynamic> data) {
    final status = data['appointmentStatus']?.toString() ?? '';
    switch (status) {
      case 'Đã xác nhận':
        return const Color(0xFF23865A);
      case 'Đã hủy':
      case 'Từ chối':
        return const Color(0xFFC44747);
      case 'Đã khám':
        return const Color(0xFF4267A8);
      default:
        return _notificationPrimary;
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(widget.userId)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return const Center(child: Text('Chưa tải được tùy chọn thông báo.'));
        }
        return _buildNotifications(
          context,
          NotificationPreferences.fromUser(snapshot.data?.data()),
        );
      },
    );
  }

  Widget _buildNotifications(
    BuildContext context,
    Map<String, dynamic> preferences,
  ) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _notificationsQuery.snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Không tải được thông báo. Hãy kiểm tra kết nối và Firestore Rules.\n\n${snapshot.error}',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }

        final documents = (snapshot.data?.docs ?? [])
            .where(
              (doc) => NotificationPreferences.visible(doc.data(), preferences),
            )
            .toList();
        documents.sort(
          (a, b) => _createdAt(b.data()).compareTo(_createdAt(a.data())),
        );
        final rows = <_NoticeRow>[
          for (final document in documents)
            _NoticeRow(document.data(), reference: document.reference),
          for (final notice in widget.careNotices)
            _NoticeRow(notice.toData(widget.careReadIds), careId: notice.id),
        ]..sort((a, b) => _createdAt(b.data).compareTo(_createdAt(a.data)));
        final unreadCount = rows
            .where((row) => row.data['isRead'] != true)
            .length;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Thông báo',
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          unreadCount == 0
                              ? 'Bạn đã xem tất cả thông báo.'
                              : 'Bạn có $unreadCount thông báo chưa đọc.',
                          style: const TextStyle(color: Colors.black54),
                        ),
                      ],
                    ),
                  ),
                  if (unreadCount > 0)
                    TextButton.icon(
                      onPressed: () => _markEverythingRead(documents),
                      icon: const Icon(Icons.done_all_rounded, size: 18),
                      label: const Text('Đọc tất cả'),
                    ),
                  IconButton(
                    tooltip: 'Tùy chọn thông báo',
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => NotificationSettingsDialog(
                        userId: widget.userId,
                        preferences: preferences,
                      ),
                    ),
                    icon: const Icon(Icons.tune_rounded),
                  ),
                ],
              ),
            ),
            Expanded(
              child: rows.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 92,
                              height: 92,
                              decoration: BoxDecoration(
                                color: const Color(0xFFDDF3F2),
                                borderRadius: BorderRadius.circular(28),
                              ),
                              child: const Icon(
                                Icons.notifications_none_rounded,
                                color: _notificationPrimary,
                                size: 48,
                              ),
                            ),
                            const SizedBox(height: 18),
                            const Text(
                              'Chưa có thông báo',
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Thông báo về lịch đặt và trạng thái khám sẽ xuất hiện tại đây.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.black54,
                                height: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                      itemCount: rows.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final row = rows[index];
                        final data = row.data;
                        final isRead = data['isRead'] == true;
                        final color = _colorFor(data);
                        final title =
                            data['title']?.toString() ?? 'Thông báo lịch khám';
                        final message = data['message']?.toString() ?? '';

                        return Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: () {
                              if (isRead) return;
                              if (row.careId != null) {
                                _markCareRead([row.careId!]);
                              } else if (row.reference != null) {
                                _markAsRead(row.reference!, data);
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: isRead
                                    ? Colors.white
                                    : const Color(0xFFEAF6F5),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: isRead
                                      ? const Color(0xFFE5EAEE)
                                      : const Color(0xFFB8DEDA),
                                ),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      color: color.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: Icon(_iconFor(data), color: color),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Expanded(
                                              child: Text(
                                                title,
                                                style: TextStyle(
                                                  fontWeight: isRead
                                                      ? FontWeight.w600
                                                      : FontWeight.w800,
                                                  fontSize: 14,
                                                ),
                                              ),
                                            ),
                                            if (!isRead) ...[
                                              const SizedBox(width: 8),
                                              Container(
                                                width: 8,
                                                height: 8,
                                                margin: const EdgeInsets.only(
                                                  top: 5,
                                                ),
                                                decoration: const BoxDecoration(
                                                  color: _notificationPrimary,
                                                  shape: BoxShape.circle,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        if (message.isNotEmpty) ...[
                                          const SizedBox(height: 6),
                                          Text(
                                            message,
                                            style: const TextStyle(
                                              color: Colors.black54,
                                              height: 1.4,
                                            ),
                                          ),
                                        ],
                                        const SizedBox(height: 8),
                                        Text(
                                          _formatCreatedAt(data),
                                          style: const TextStyle(
                                            color: Colors.black45,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _NoticeRow {
  final Map<String, dynamic> data;
  final DocumentReference<Map<String, dynamic>>? reference;
  final String? careId;

  const _NoticeRow(this.data, {this.reference, this.careId});
}
