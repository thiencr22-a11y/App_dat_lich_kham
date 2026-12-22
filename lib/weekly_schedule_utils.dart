
/// Utilities for expanding a weekly recurrence into concrete calendar dates.
/// DateTime.weekday follows ISO-8601: Monday = 1 ... Sunday = 7.
List<DateTime> generateWeeklyScheduleDates({
  required DateTime startDate,
  required DateTime endDate,
  required Set<int> weekdays,
}) {
  final start = DateTime(startDate.year, startDate.month, startDate.day);
  final end = DateTime(endDate.year, endDate.month, endDate.day);

  if (start.isAfter(end) || weekdays.isEmpty) {
    return const [];
  }

  final validWeekdays = weekdays.where((day) => day >= 1 && day <= 7).toSet();
  if (validWeekdays.isEmpty) {
    return const [];
  }

  final dates = <DateTime>[];
  for (
  var date = start;
  !date.isAfter(end);
  date = date.add(const Duration(days: 1))
  ) {
    if (validWeekdays.contains(date.weekday)) {
      dates.add(date);
    }
  }

  return dates;
}

/// Sinh danh sách khung giờ khám từ giờ bắt đầu, giờ kết thúc và khoảng nghỉ.
///
/// - Thời gian sử dụng định dạng HH:mm.
/// - slotDurationMinutes là thời lượng của mỗi lượt khám tính bằng phút.
/// - breakStart và breakEnd có thể để trống nếu không có giờ nghỉ.
/// - Trả về danh sách rỗng nếu cấu hình thời gian không hợp lệ.
List<String> generateScheduleSlots({
  required String startTime,
  required String endTime,
  String? breakStart,
  String? breakEnd,
  required int slotDurationMinutes,
}) {
  int? toMinutes(String? value) {
    if (value == null || value.length != 5 || value[2] != ':') {
      return null;
    }

    final parts = value.split(':');
    if (parts.length != 2) return null;

    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);

    if (hour == null ||
        minute == null ||
        hour < 0 ||
        hour > 23 ||
        minute < 0 ||
        minute > 59) {
      return null;
    }

    return hour * 60 + minute;
  }

  String formatMinutes(int value) {
    final hour = (value ~/ 60).toString().padLeft(2, '0');
    final minute = (value % 60).toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  final start = toMinutes(startTime);
  final end = toMinutes(endTime);

  if (start == null ||
      end == null ||
      start >= end ||
      slotDurationMinutes <= 0) {
    return const [];
  }

  final hasBreakStart = breakStart != null && breakStart.isNotEmpty;
  final hasBreakEnd = breakEnd != null && breakEnd.isNotEmpty;

  // Không cho phép chỉ khai báo một đầu của khoảng nghỉ.
  if (hasBreakStart != hasBreakEnd) {
    return const [];
  }

  var pauseStart = 0;
  var pauseEnd = 0;

  if (hasBreakStart && hasBreakEnd) {
    final parsedPauseStart = toMinutes(breakStart);
    final parsedPauseEnd = toMinutes(breakEnd);

    if (parsedPauseStart == null ||
        parsedPauseEnd == null ||
        parsedPauseStart >= parsedPauseEnd ||
        parsedPauseStart < start ||
        parsedPauseEnd > end) {
      return const [];
    }

    pauseStart = parsedPauseStart;
    pauseEnd = parsedPauseEnd;
  }

  final slots = <String>[];

  for (
  var minute = start;
  minute + slotDurationMinutes <= end;
  minute += slotDurationMinutes
  ) {
    final slotEnd = minute + slotDurationMinutes;

    final overlapsBreak = hasBreakStart &&
        minute < pauseEnd &&
        slotEnd > pauseStart;

    if (!overlapsBreak) {
      slots.add(formatMinutes(minute));
    }
  }

  return slots;
}
