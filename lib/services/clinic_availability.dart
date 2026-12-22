import 'clinic_assistant_service.dart';

/// Computes public availability from the same slot fields used by booking.
class ClinicAvailability {
  static bool isQuestion(String question) {
    final text = const ClinicAssistantService().normalizeMessage(question);
    return [
      'con cho',
      'lich trong',
      'gio trong',
      'khung gio',
      'lich truc',
      'gio kham',
    ].any(text.contains);
  }

  static DateTime? requestedDate(String question, DateTime now) {
    final text = const ClinicAssistantService().normalizeMessage(question);
    final today = DateTime(now.year, now.month, now.day);
    if (text.contains('hom nay')) return today;
    if (text.contains('ngay kia')) {
      return DateTime(now.year, now.month, now.day + 2);
    }
    if (text.contains('ngay mai')) {
      return DateTime(now.year, now.month, now.day + 1);
    }
    final match = RegExp(r'\b(\d{1,2})[/-](\d{1,2})[/-](\d{4})\b')
        .firstMatch(question);
    final iso = RegExp(r'\b(\d{4})-(\d{2})-(\d{2})\b').firstMatch(question);
    if (match == null && iso == null) return null;
    final year = int.parse(iso != null ? iso[1]! : match![3]!);
    final month = int.parse(iso != null ? iso[2]! : match![2]!);
    final day = int.parse(iso != null ? iso[3]! : match![1]!);
    final date = DateTime(year, month, day);
    return date.year == year && date.month == month && date.day == day
        ? date
        : null;
  }

  static String dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  static String summarize({
    required String date,
    required List<Map<String, dynamic>> schedules,
    required List<Map<String, dynamic>> slots,
    required Set<String> activeDoctorIds,
    String? specialtyId,
    String? specialtyName,
    String? earliestTime,
  }) {
    final booked = <String, int>{};
    for (final slot in slots) {
      if (slot['dateKey'] != date) continue;
      final id = slot['doctorId']?.toString() ?? '';
      final time = slot['time']?.toString() ?? '';
      final count =
          (slot['bookedCount'] as num?)?.toInt() ??
          (slot['status'] == 'booked' ? 1 : 0);
      booked['${id}_$time'] = count;
    }
    final remaining = <String, Map<String, int>>{};
    final validTime = RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$');
    for (final schedule in schedules) {
      final id = schedule['doctorId']?.toString() ?? '';
      if (schedule['dateKey'] != date ||
          schedule['isActive'] != true ||
          !activeDoctorIds.contains(id) ||
          (specialtyId != null && schedule['specialtyId'] != specialtyId)) {
        continue;
      }
      final capacity = (schedule['capacityPerSlot'] as num?)?.toInt() ?? 5;
      final times = schedule['validSlots'];
      if (capacity <= 0 || times is! List) continue;
      for (final time in times.whereType<String>().toSet()) {
        if (!validTime.hasMatch(time) ||
            (earliestTime != null && time.compareTo(earliestTime) <= 0)) {
          continue;
        }
        final free = capacity - (booked['${id}_$time'] ?? 0);
        if (free > 0) remaining.putIfAbsent(time, () => {})[id] = free;
      }
    }
    final times = remaining.keys.toList()..sort();
    final label = specialtyName ?? 'các chuyên khoa';
    if (times.isEmpty) {
      return 'Chưa thấy khung giờ còn chỗ cho $label ngày $date.';
    }
    final lines = times
        .map((time) {
          final doctors = remaining[time]!;
          final count = doctors.values.fold<int>(
            0,
            (sum, value) => sum + value,
          );
          return '$time · $count chỗ · ${doctors.length} bác sĩ';
        })
        .join('\n');
    return 'Khung giờ còn chỗ · $label · $date\n$lines\n\n'
        'Số chỗ có thể thay đổi. Vào Đặt lịch để xác nhận khung giờ.';
  }
}
