import 'package:flutter_test/flutter_test.dart';
import 'package:app_dat_lich_cho_phong_kham_da_khoa/notification_content.dart';

void main() {
  const details = {
    'doctor': 'BS. Nguyễn Minh Anh',
    'specialty': 'Tim mạch',
    'date': '28/11/2026',
    'time': '09:00',
  };

  test('confirmed status produces a confirmation notification', () {
    final content = notificationContentForStatus(
      status: 'Đã xác nhận',
      doctor: details['doctor']!,
      specialty: details['specialty']!,
      date: details['date']!,
      time: details['time']!,
    );

    expect(content.title, 'Lịch khám đã được xác nhận');
    expect(content.message, contains('09:00'));
  });

  test('rejected status tells patient to choose another time', () {
    final content = notificationContentForStatus(
      status: 'Từ chối',
      doctor: details['doctor']!,
      specialty: details['specialty']!,
      date: details['date']!,
      time: details['time']!,
    );

    expect(content.title, 'Yêu cầu đặt lịch chưa được chấp nhận');
    expect(content.message, contains('khung giờ khác'));
  });
}
