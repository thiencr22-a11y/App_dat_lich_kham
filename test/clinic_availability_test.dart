import 'package:app_dat_lich_cho_phong_kham_da_khoa/services/clinic_availability.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Đọc ngày tương đối và ngày nhập hợp lệ', () {
    final now = DateTime(2026, 12, 18, 9);
    expect(
      ClinicAvailability.requestedDate('Giờ trống ngày mai', now),
      DateTime(2026, 12, 19),
    );
    expect(
      ClinicAvailability.requestedDate('Khung giờ 20/12/2026', now),
      DateTime(2026, 12, 20),
    );
    expect(
      ClinicAvailability.requestedDate('Khung giờ 31/02/2026', now),
      isNull,
    );
    expect(
      ClinicAvailability.requestedDate('Khung giờ 2026-12-20', now),
      DateTime(2026, 12, 20),
    );
  });

  test('Chỉ cộng chỗ còn lại của bác sĩ đang trực', () {
    final result = ClinicAvailability.summarize(
      date: '2026-12-19',
      activeDoctorIds: {'a', 'b'},
      schedules: [
        {
          'doctorId': 'a',
          'dateKey': '2026-12-19',
          'isActive': true,
          'validSlots': ['09:00', '10:00'],
          'capacityPerSlot': 3,
        },
        {
          'doctorId': 'b',
          'dateKey': '2026-12-19',
          'isActive': true,
          'validSlots': ['09:00'],
          'capacityPerSlot': 2,
        },
        {
          'doctorId': 'c',
          'dateKey': '2026-12-19',
          'isActive': true,
          'validSlots': ['11:00'],
          'capacityPerSlot': 5,
        },
      ],
      slots: [
        {
          'doctorId': 'a',
          'dateKey': '2026-12-19',
          'time': '09:00',
          'bookedCount': 2,
        },
        {
          'doctorId': 'b',
          'dateKey': '2026-12-19',
          'time': '09:00',
          'bookedCount': 2,
        },
      ],
    );
    expect(result, contains('09:00 · 1 chỗ · 1 bác sĩ'));
    expect(result, contains('10:00 · 3 chỗ · 1 bác sĩ'));
    expect(result, isNot(contains('11:00')));
  });
}
