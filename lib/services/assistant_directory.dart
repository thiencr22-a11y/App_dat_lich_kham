import 'clinic_assistant_service.dart';

/// Formats the active clinic directory from the same fields used by booking.
String? buildAssistantDirectory({
  required String question,
  required Map<String, Map<String, dynamic>> specialties,
  required List<Map<String, dynamic>> doctors,
  required bool showDoctors,
}) {
  final names = <String, String>{
    for (final entry in specialties.entries)
      if (entry.value['isActive'] != false &&
          (entry.value['name']?.toString().trim() ?? '').isNotEmpty)
        entry.key: entry.value['name'].toString().trim(),
  };
  if (names.isEmpty) return null;
  if (!showDoctors) {
    final sorted = names.values.toList()..sort();
    return 'Chuyên khoa đang hoạt động\n${sorted.join('\n')}';
  }
  const normalizer = ClinicAssistantService();
  final query = normalizer.normalizeMessage(question);
  final matched = names.entries
      .where(
        (entry) => query.contains(normalizer.normalizeMessage(entry.value)),
      )
      .map((entry) => entry.key)
      .toSet();
  final lines = <String>[];
  for (final doctor in doctors) {
    final id = doctor['specialtyId']?.toString() ?? '';
    final name = doctor['name']?.toString().trim() ?? '';
    if (doctor['isActive'] == false || name.isEmpty || !names.containsKey(id)) {
      continue;
    }
    if (matched.isNotEmpty && !matched.contains(id)) continue;
    lines.add('$name · ${names[id]}');
  }
  if (lines.isEmpty) return null;
  lines.sort();
  return 'Bác sĩ đang hoạt động\n${lines.take(12).join('\n')}\n\n'
      'Vào Đặt lịch để xem bác sĩ còn chỗ theo ngày và giờ.';
}

/// Recognizes explicit appointment lookups while preserving case in IDs.
String? parseAppointmentLookup(String question) {
  final parts = question.trim().split(RegExp(r'\s+'));
  if (parts.length != 3) return null;
  final prefix = const ClinicAssistantService().normalizeMessage(
    '${parts[0]} ${parts[1]}',
  );
  if (!['tra lich', 'tim lich'].contains(prefix) ||
      !RegExp(r'^[a-zA-Z0-9_-]{1,150}$').hasMatch(parts[2])) {
    return null;
  }
  return parts[2];
}
