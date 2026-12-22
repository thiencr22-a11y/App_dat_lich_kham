import 'package:app_dat_lich_cho_phong_kham_da_khoa/services/care_notice_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Nhắc lịch và tái khám ngày mai, không tạo trùng', () {
    final now = DateTime(2026, 12, 18, 10);
    final appointment = {
      '_id': 'a',
      'status': 'Đã xác nhận',
      'dateKey': '2026-12-19',
      'time': '09:00',
    };
    final notices = CareNoticeService.build(
      appointments: [
        appointment,
        appointment,
        {'_id': 'b', 'status': 'Đã hủy', 'dateKey': '2026-12-19'},
      ],
      records: [
        {'_id': 'r', 'followUpDate': '19/12/2026', 'dateKey': '2026-12-01'},
      ],
      promotions: [],
      now: now,
    );
    expect(
      notices.where((notice) => notice.type == 'appointment_reminder').length,
      1,
    );
    expect(
      notices.where((notice) => notice.type == 'followup_reminder').length,
      1,
    );
    expect(notices.where((notice) => notice.type == 'visit_result').length, 1);
  });

  test('Chỉ hiển thị ưu đãi còn hiệu lực và còn lượt', () {
    final now = DateTime(2026, 12, 18, 10);
    final notices = CareNoticeService.build(
      appointments: [],
      records: [],
      now: now,
      promotions: [
        {
          '_id': 'ok',
          'isActive': true,
          'startsAt': now.subtract(const Duration(days: 1)),
          'endsAt': now.add(const Duration(days: 1)),
        },
        {
          '_id': 'full',
          'isActive': true,
          'startsAt': now,
          'endsAt': now.add(const Duration(days: 1)),
          'usageLimit': 1,
          'usedCount': 1,
        },
      ],
    );
    expect(notices.map((notice) => notice.id), ['promo_ok']);
  });
}
