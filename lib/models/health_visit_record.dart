import 'dart:convert';

/// A read model for the visit snapshots already stored by the doctor.
class HealthVisitRecord {
  final String id;
  final Map<String, dynamic> data;
  final DateTime? fallbackDate;

  const HealthVisitRecord(this.id, this.data, {this.fallbackDate});

  String field(String key) => data[key]?.toString().trim() ?? '';

  String get subjectKey {
    final profileId = field('patientProfileId');
    if (profileId.isNotEmpty) return profileId;
    final relationship = field('patientRelationship');
    if (relationship.isNotEmpty && relationship != 'Bản thân') {
      return 'legacy:${field('patientName')}:$relationship';
    }
    return 'self';
  }

  String get patientLabel {
    final name = field('patientName');
    if (name.isNotEmpty) return name;
    return subjectKey == 'self' ? 'Bản thân' : 'Người thân';
  }

  DateTime? get visitDate =>
      parseVisitDate(field('dateKey')) ??
      parseVisitDate(field('date')) ??
      fallbackDate;

  DateTime? get followUpDate => parseVisitDate(field('followUpDate'));

  static DateTime? parseVisitDate(String value) {
    final text = value.trim();
    final iso = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text);
    final local = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(text);
    if (iso == null && local == null) return null;
    final year = int.parse(iso != null ? iso.group(1)! : local!.group(3)!);
    final month = int.parse(iso != null ? iso.group(2)! : local!.group(2)!);
    final day = int.parse(iso != null ? iso.group(3)! : local!.group(1)!);
    final date = DateTime(year, month, day);
    return date.year == year && date.month == month && date.day == day
        ? date
        : null;
  }

  String toPrintHtml() {
    const escape = HtmlEscape();
    String safe(String text) => escape.convert(text);
    const labels = {
      'patientName': 'Người được khám',
      'date': 'Ngày khám',
      'time': 'Giờ khám',
      'specialty': 'Chuyên khoa',
      'doctorName': 'Bác sĩ',
      'chiefComplaint': 'Lý do khám',
      'symptoms': 'Triệu chứng và ghi nhận',
      'diagnosis': 'Chẩn đoán',
      'conclusion': 'Kết luận',
      'treatmentPlan': 'Hướng điều trị / chỉ định',
      'prescription': 'Đơn thuốc',
      'followUpDate': 'Ngày tái khám',
    };
    final sections = StringBuffer();
    for (final entry in labels.entries) {
      var value = field(entry.key);
      if (entry.key == 'date' && value.isEmpty) value = field('dateKey');
      if (value.isEmpty) continue;
      sections.write(
        '<section><strong>${safe(entry.value)}</strong>'
        '<div>${safe(value)}</div></section>',
      );
    }
    return '<!doctype html><html lang="vi"><head><meta charset="utf-8">'
        '<title>Phiếu kết quả khám MEDORA</title><style>'
        'body{font-family:Arial,sans-serif;color:#173b3d;max-width:760px;margin:28px auto;padding:0 18px}'
        'h1{font-size:22px}section{margin:0 0 14px;break-inside:avoid}'
        'section div{white-space:pre-wrap;color:#222;margin-top:4px}'
        '@media print{body{margin:0;max-width:none}}'
        '</style></head><body><h1>MEDORA · Phiếu kết quả khám</h1>'
        '$sections</body></html>';
  }
}
