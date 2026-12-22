import 'package:flutter_test/flutter_test.dart';
import 'package:app_dat_lich_cho_phong_kham_da_khoa/models/enterprise_availability.dart';

void main() {
  test('Chỉ hiển thị giờ đúng khoa, có bác sĩ hoạt động và còn chỗ', () {
    final slots = calculateEnterpriseAvailability(
      specialtyId: 'internal',
      activeDoctorIds: {'a', 'b', 'c'},
      schedules: [
        {
          'doctorId': 'a',
          'specialtyId': 'internal',
          'isActive': true,
          'capacityPerSlot': 2,
          'validSlots': ['08:00', '09:00'],
        },
        {
          'doctorId': 'b',
          'specialtyId': 'internal',
          'isActive': true,
          'capacityPerSlot': 1,
          'validSlots': ['08:00'],
        },
        {
          'doctorId': 'c',
          'specialtyId': 'other',
          'isActive': true,
          'validSlots': ['10:00'],
        },
        {
          'doctorId': 'd',
          'specialtyId': 'internal',
          'isActive': true,
          'validSlots': ['11:00'],
        },
      ],
      bookedSlots: [
        {'doctorId': 'a', 'time': '08:00', 'bookedCount': 1},
        {'doctorId': 'a', 'time': '09:00', 'bookedCount': 2},
        {'doctorId': 'b', 'time': '08:00', 'status': 'booked'},
      ],
    );
    expect(slots, {
      '08:00': {'a': 1},
    });
  });

  test('Không có lịch trực thì không có giờ đặt', () {
    expect(
      calculateEnterpriseAvailability(
        specialtyId: 'internal',
        activeDoctorIds: {},
        schedules: [],
        bookedSlots: [],
      ),
      isEmpty,
    );
  });
}
