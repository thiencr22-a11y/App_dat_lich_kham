import 'package:flutter_test/flutter_test.dart';
import 'package:app_dat_lich_cho_phong_kham_da_khoa/weekly_schedule_utils.dart';

void main() {
  test('generates selected weekdays inclusively inside the date range', () {
    final dates = generateWeeklyScheduleDates(
      startDate: DateTime(2026, 11, 30), // Monday
      endDate: DateTime(2026, 12, 6), // Sunday
      weekdays: {1, 3, 5}, // Monday, Wednesday, Friday
    );

    expect(dates, [
      DateTime(2026, 11, 30),
      DateTime(2026, 12, 2),
      DateTime(2026, 12, 4),
    ]);
  });

  test('returns an empty list when no weekday is selected', () {
    expect(
      generateWeeklyScheduleDates(
        startDate: DateTime(2026, 11, 30),
        endDate: DateTime(2026, 12, 6),
        weekdays: {},
      ),
      isEmpty,
    );
  });

  test('returns an empty list when the date range is reversed', () {
    expect(
      generateWeeklyScheduleDates(
        startDate: DateTime(2026, 12, 6),
        endDate: DateTime(2026, 11, 30),
        weekdays: {1, 2, 3, 4, 5, 6, 7},
      ),
      isEmpty,
    );
  });

  test('ignores invalid weekday numbers', () {
    final dates = generateWeeklyScheduleDates(
      startDate: DateTime(2026, 11, 30),
      endDate: DateTime(2026, 12, 2),
      weekdays: {0, 8, 3},
    );

    expect(dates, [DateTime(2026, 12, 2)]);
  });
}
