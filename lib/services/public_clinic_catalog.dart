import 'clinic_assistant_service.dart';

/// A compact view of the public service catalog used in assistant responses.
class PublicClinicCatalog {
  final Map<String, List<String>?> sections;

  const PublicClinicCatalog(this.sections);

  static bool isServiceQuestion(String question) {
    final text = const ClinicAssistantService().normalizeMessage(question);
    return [
      'goi kham',
      'bang gia',
      'chi phi',
      'gia kham',
      'khuyen mai',
      'uu dai',
      'ma giam',
      'giam gia',
    ].any(text.contains);
  }

  static String _short(Object? value, [int limit = 350]) {
    final text = (value?.toString() ?? '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return text.length <= limit ? text : '${text.substring(0, limit)}…';
  }

  static String _money(Object? value) {
    if (value is! num) return 'Chưa có giá';
    final digits = value.toInt().toString();
    return '${digits.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.')} đ';
  }

  /// Only named catalog fields are formatted. Unavailable sections stay null.
  factory PublicClinicCatalog.fromData(
    Map<String, List<Map<String, dynamic>>?> data,
    DateTime now,
  ) {
    final sections = <String, List<String>?>{};
    for (final entry in data.entries) {
      final rows = entry.value;
      if (rows == null) {
        sections[entry.key] = null;
        continue;
      }
      final lines = <String>[];
      for (final row in rows) {
        if (row['isActive'] == false) continue;
        final name = _short(row['name'], 100);
        if (name.isEmpty) continue;
        switch (entry.key) {
          case 'Chuyên khoa':
            lines.add(name);
          case 'Bác sĩ':
            lines.add('$name · ${_short(row['specialty'], 100)}');
          case 'Gói khám':
            final includes = row['includes'];
            final items = includes is List
                ? includes.take(10).map((item) => _short(item, 70)).join(', ')
                : '';
            lines.add(
              '$name · ${_money(row['price'])} · ${_short(row['durationMinutes'], 20)} phút · ${_short(row['description'])} · $items',
            );
          case 'Ưu đãi':
            final start = row['startsAt'];
            final end = row['endsAt'];
            if (row['isActive'] != true ||
                start is! DateTime ||
                end is! DateTime ||
                now.isBefore(start) ||
                now.isAfter(end)) {
              continue;
            }
            final limit = row['usageLimit'];
            final used = row['usedCount'];
            if (limit is num && limit > 0 && used is num && used >= limit) {
              continue;
            }
            final type = row['discountType'];
            final value = row['discountValue'];
            final discount = type == 'percent' ? '$value%' : _money(value);
            lines.add(
              '${_short(row['code'], 30)} · $name · giảm $discount · '
              'đơn tối thiểu ${_money(row['minOrderValue'])} · '
              'giảm tối đa ${_money(row['maxDiscount'])} · '
              'đến ${end.toLocal().toString().split('.').first} · ${_short(row['description'])}',
            );
        }
      }
      lines.sort();
      sections[entry.key] = lines.take(40).toList();
    }
    return PublicClinicCatalog(sections);
  }

  String get context => sections.entries
      .map((entry) {
        final lines = entry.value;
        return '${entry.key} · ${lines == null
            ? 'Chưa tải được'
            : lines.isEmpty
            ? 'Chưa có dữ liệu'
            : lines.join(' | ')}';
      })
      .join('\n');

  String serviceReply(String question) {
    final text = const ClinicAssistantService().normalizeMessage(question);
    final wantsPromo = [
      'khuyen mai',
      'uu dai',
      'ma giam',
      'giam gia',
    ].any(text.contains);
    final wantsPackages = [
      'goi kham',
      'bang gia',
      'chi phi',
      'gia kham',
    ].any(text.contains);
    final keys = [if (wantsPackages) 'Gói khám', if (wantsPromo) 'Ưu đãi'];
    final result = keys
        .map((key) {
          final lines = sections[key];
          return '$key\n${lines == null
              ? 'Chưa tải được dữ liệu.'
              : lines.isEmpty
              ? 'Hiện chưa có mục phù hợp.'
              : lines.join('\n')}';
        })
        .join('\n\n');
    return '$result\n\nKiểm tra điều kiện áp dụng khi đặt lịch.';
  }
}
