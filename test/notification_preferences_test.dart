import 'package:app_dat_lich_cho_phong_kham_da_khoa/models/notification_preferences.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Nhắc lịch và ưu đãi tuân theo tùy chọn riêng', () {
    expect(NotificationPreferences.enabled({}, 'appointment_status'), isTrue);
    expect(NotificationPreferences.enabled({}, 'promotion'), isFalse);
    expect(
      NotificationPreferences.enabled({'promotions': true}, 'promotion'),
      isTrue,
    );
    expect(
      NotificationPreferences.visible(
        {'type': 'followup_reminder'},
        {'reminders': false},
      ),
      isFalse,
    );
    expect(
      NotificationPreferences.visible(
        {'type': 'visit_result'},
        {'results': false},
      ),
      isFalse,
    );
  });

  test('Tài khoản cũ có tùy chọn mặc định', () {
    expect(NotificationPreferences.fromUser(null), isEmpty);
    expect(
      NotificationPreferences.fromUser({
        'notificationPreferences': {'reminders': false},
      }),
      {'reminders': false},
    );
  });
}
