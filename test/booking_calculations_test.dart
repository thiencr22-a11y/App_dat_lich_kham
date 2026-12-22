import 'package:app_dat_lich_cho_phong_kham_da_khoa/models/booking_calculations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Giảm giá gói khám', () {
    test('Phần trăm áp dụng mức trần', () {
      expect(
        calculateBookingDiscount(
          price: 2000000,
          type: 'percent',
          value: 10,
          maxDiscount: 100000,
        ),
        100000,
      );
    });
    test('Giảm cố định không vượt giá gói', () {
      expect(
        calculateBookingDiscount(price: 50000, type: 'fixed', value: 100000),
        50000,
      );
    });
    test('Bỏ giá trị và loại giảm không hợp lệ', () {
      expect(
        calculateBookingDiscount(price: 100000, type: 'unknown', value: 10),
        0,
      );
      expect(calculateBookingDiscount(price: 0, type: 'percent', value: 10), 0);
      expect(
        calculateBookingDiscount(price: 100000, type: 'fixed', value: -1),
        0,
      );
    });
  });

  test('Số thứ tự tiếp theo giữ giá trị đã lưu và đọc dữ liệu cũ', () {
    expect(bookingSlotCounters(false, {}), (count: 0, next: 1));
    expect(bookingSlotCounters(true, {'status': 'booked'}), (
      count: 1,
      next: 2,
    ));
    expect(
      bookingSlotCounters(true, {'bookedCount': 2, 'nextQueueNumber': 5}),
      (count: 2, next: 5),
    );
  });
}
