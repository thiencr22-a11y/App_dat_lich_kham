import 'booking_calculations.dart';

Map<String, Map<String, int>> calculateEnterpriseAvailability({
  required String specialtyId,
  required Iterable<Map<String, dynamic>> schedules,
  required Set<String> activeDoctorIds,
  required Iterable<Map<String, dynamic>> bookedSlots,
}) {
  final counts = <String, int>{};
  for (final data in bookedSlots) {
    final doctorId = data['doctorId']?.toString() ?? '';
    final time = data['time']?.toString() ?? '';
    counts['${doctorId}_$time'] = bookingSlotCounters(true, data).count;
  }
  final slots = <String, Map<String, int>>{};
  for (final data in schedules) {
    final doctorId = data['doctorId']?.toString() ?? '';
    if (data['isActive'] != true ||
        data['specialtyId'] != specialtyId ||
        !activeDoctorIds.contains(doctorId) ||
        data['validSlots'] is! List) {
      continue;
    }
    final capacity = (data['capacityPerSlot'] as num?)?.toInt() ?? 5;
    for (final time in (data['validSlots'] as List).whereType<String>()) {
      if (!RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$').hasMatch(time)) continue;
      final remaining = capacity - (counts['${doctorId}_$time'] ?? 0);
      if (remaining > 0) (slots[time] ??= {})[doctorId] = remaining;
    }
  }
  return slots;
}
