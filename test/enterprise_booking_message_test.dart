import 'package:flutter_test/flutter_test.dart';
import 'package:app_dat_lich_cho_phong_kham_da_khoa/services/enterprise_booking_service.dart';

void main() {
  test('Thông báo khi hết bác sĩ hướng dẫn chọn lại giờ', () {
    expect(
      enterpriseBookingFailureMessage(StateError('SESSION_FULL')),
      contains('Không còn bác sĩ'),
    );
  });

  test('Lỗi chưa xác định không hiển thị chi tiết kỹ thuật', () {
    expect(
      enterpriseBookingFailureMessage(Exception('internal detail')),
      isNot(contains('internal detail')),
    );
  });
}
