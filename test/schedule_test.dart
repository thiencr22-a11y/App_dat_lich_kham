import 'package:app_dat_lich_cho_phong_kham_da_khoa/weekly_schedule_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app_dat_lich_cho_phong_kham_da_khoa/main.dart';

void main() {
  test('generateScheduleSlots creates regular slots and skips lunch break', () {
    final slots = generateScheduleSlots(
      startTime: '08:00',
      endTime: '12:00',
      breakStart: '10:00',
      breakEnd: '10:30',
      slotDurationMinutes: 30,
    );

    expect(slots, [
      '08:00',
      '08:30',
      '09:00',
      '09:30',
      '10:30',
      '11:00',
      '11:30',
    ]);
  });

  test('generateScheduleSlots rejects invalid times', () {
    expect(
      generateScheduleSlots(
        startTime: '17:00',
        endTime: '08:00',
        slotDurationMinutes: 30,
      ),
      isEmpty,
    );
  });

  test('formatDateKey uses yyyy-MM-dd', () {
    expect(formatDateKey(DateTime(2026, 11, 27)), '2026-11-27');
  });
}
