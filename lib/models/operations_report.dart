import 'dart:convert';

import 'health_visit_record.dart';

class ReportPeriod {
  final DateTime start;
  final DateTime endExclusive;

  ReportPeriod(DateTime start, DateTime endExclusive)
    : start = DateTime(start.year, start.month, start.day),
      endExclusive = DateTime(
        endExclusive.year,
        endExclusive.month,
        endExclusive.day,
      );

  factory ReportPeriod.day(DateTime date) =>
      ReportPeriod(date, DateTime(date.year, date.month, date.day + 1));

  factory ReportPeriod.week(DateTime date) {
    final start = DateTime(date.year, date.month, date.day - date.weekday + 1);
    return ReportPeriod(
      start,
      DateTime(start.year, start.month, start.day + 7),
    );
  }

  factory ReportPeriod.month(DateTime date) => ReportPeriod(
    DateTime(date.year, date.month),
    DateTime(date.year, date.month + 1),
  );

  factory ReportPeriod.year(DateTime date) =>
      ReportPeriod(DateTime(date.year), DateTime(date.year + 1));

  bool contains(DateTime date) =>
      !date.isBefore(start) && date.isBefore(endExclusive);

  static String label(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';

  String get description =>
      '${label(start)} – ${label(endExclusive.subtract(const Duration(days: 1)))}';
}

class ReportAppointment {
  final Map<String, dynamic> data;
  final DateTime? date;

  ReportAppointment(this.data, {DateTime? date})
    : date =
          date ??
          HealthVisitRecord.parseVisitDate(data['dateKey']?.toString() ?? '') ??
          HealthVisitRecord.parseVisitDate(data['date']?.toString() ?? '');

  String text(String key) => data[key]?.toString().trim() ?? '';
  int number(String key) {
    final value = data[key];
    return value is num
        ? value.toInt()
        : int.tryParse(value?.toString() ?? '') ?? 0;
  }

  String get status => text('status');
  bool get isEnterprise => text('bookingType') == 'enterprise';
  bool get cancelled => status == 'Đã hủy' || status == 'Từ chối';
  bool get completed => status == 'Đã khám';
  bool get hasPromotion =>
      text('promotionId').isNotEmpty || text('promotionCode').isNotEmpty;
  int get bookingValue {
    final price = number('examPackagePrice');
    if (!hasPromotion) return price;
    if (data['promotionFinalAmount'] is num) {
      return number('promotionFinalAmount');
    }
    return (price - number('promotionDiscountAmount'))
        .clamp(0, price < 0 ? 0 : price)
        .toInt();
  }

  String get patientKey {
    final id = text('patientId');
    if (id.isEmpty) return '';
    final profile = text('patientProfileId');
    return '$id|${profile.isEmpty ? 'self' : profile}';
  }
}

class ReportGroup {
  final String name;
  int total = 0;
  int completed = 0;
  int value = 0;

  ReportGroup(this.name);

  void add(ReportAppointment appointment) {
    total++;
    if (appointment.completed) completed++;
    if (!appointment.cancelled) value += appointment.bookingValue;
  }
}

class OperationsReport {
  final ReportPeriod period;
  final List<ReportAppointment> appointments;
  final int undatedCount;
  final Map<String, int> statuses = {};
  final Map<String, ReportGroup> doctors = {};
  final Map<String, ReportGroup> specialties = {};
  final Map<String, ReportGroup> packages = {};
  final Map<String, int> promotions = {};
  final Map<String, int> trend = {};
  final Set<String> patients = {};
  int bookingValue = 0;
  int completedValue = 0;

  OperationsReport._(this.period, this.appointments, this.undatedCount);

  factory OperationsReport(
    ReportPeriod period,
    Iterable<ReportAppointment> source,
  ) {
    final all = source.toList();
    final rows =
        all.where((a) => a.date != null && period.contains(a.date!)).toList()
          ..sort((a, b) => a.date!.compareTo(b.date!));
    final report = OperationsReport._(
      period,
      rows,
      all.where((a) => a.date == null).length,
    );
    final days = period.endExclusive.difference(period.start).inDays;
    final unit = days <= 31
        ? 'day'
        : days <= 730
        ? 'month'
        : 'year';
    for (final row in rows) {
      final status = row.status.isEmpty ? 'Chưa xác định' : row.status;
      report.statuses.update(status, (n) => n + 1, ifAbsent: () => 1);
      if (row.patientKey.isNotEmpty) report.patients.add(row.patientKey);
      if (!row.cancelled) report.bookingValue += row.bookingValue;
      if (row.completed) report.completedValue += row.bookingValue;
      void group(
        Map<String, ReportGroup> groups,
        String idKey,
        String nameKey,
        String fallback,
      ) {
        final name = row.text(nameKey);
        final label = name.isEmpty ? fallback : name;
        final id = row.text(idKey);
        groups
            .putIfAbsent(id.isEmpty ? label : id, () => ReportGroup(label))
            .add(row);
      }

      group(report.doctors, 'doctorId', 'doctor', 'Chưa xác định bác sĩ');
      group(
        report.specialties,
        'specialtyId',
        'specialty',
        'Chưa xác định chuyên khoa',
      );
      group(
        report.packages,
        'examPackageId',
        'examPackageName',
        'Không chọn gói',
      );
      if (row.hasPromotion) {
        final code = row.text('promotionCode').isEmpty
            ? row.text('promotionId')
            : row.text('promotionCode');
        report.promotions.update(code, (n) => n + 1, ifAbsent: () => 1);
      }
      final date = row.date!;
      final key = unit == 'day'
          ? '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}'
          : unit == 'month'
          ? '${date.month.toString().padLeft(2, '0')}/${date.year}'
          : '${date.year}';
      report.trend.update(key, (n) => n + 1, ifAbsent: () => 1);
    }
    return report;
  }

  int count(String status) => statuses[status] ?? 0;

  List<List<Object>> exportRows() {
    final rows = <List<Object>>[
      ['Báo cáo vận hành MEDORA', period.description],
      ['Chỉ số', 'Giá trị'],
      ['Bệnh nhân có lịch', patients.length],
      ['Tổng lịch', appointments.length],
      ['Chờ xác nhận', count('Chờ xác nhận')],
      ['Đã xác nhận', count('Đã xác nhận')],
      ['Đã khám', count('Đã khám')],
      ['Vắng mặt', count('Vắng mặt')],
      ['Đã hủy', count('Đã hủy')],
      ['Từ chối', count('Từ chối')],
      ['Giá trị lịch không hủy hoặc từ chối (đ)', bookingValue],
      ['Giá trị lịch đã khám (đ)', completedValue],
      ['Lịch có mã ưu đãi', promotions.values.fold<int>(0, (a, b) => a + b)],
      ['Các giá trị trên chưa phải doanh thu thực nhận'],
      [],
      ['Trạng thái', 'Số lịch'],
      for (final entry in statuses.entries) [entry.key, entry.value],
    ];
    void addGroups(String title, Map<String, ReportGroup> groups) {
      rows.addAll([
        [],
        [title, 'Tổng lịch', 'Đã khám', 'Giá trị lịch (đ)'],
      ]);
      final sorted = groups.values.toList()
        ..sort((a, b) => b.total.compareTo(a.total));
      for (final group in sorted) {
        rows.add([group.name, group.total, group.completed, group.value]);
      }
    }

    addGroups('Bác sĩ', doctors);
    addGroups('Chuyên khoa', specialties);
    addGroups('Gói khám', packages);
    rows.addAll([
      [],
      ['Mã ưu đãi', 'Số lịch sử dụng'],
    ]);
    for (final entry in promotions.entries) {
      rows.add([entry.key, entry.value]);
    }
    return rows;
  }

  String toPrintHtml() {
    const escape = HtmlEscape();
    final rows = exportRows()
        .map(
          (row) =>
              '<tr>${row.map((cell) => '<td>${escape.convert(cell.toString())}</td>').join()}</tr>',
        )
        .join();
    return '<!doctype html><html lang="vi"><head><meta charset="utf-8"><title>Báo cáo MEDORA</title>'
        '<style>body{font-family:Arial,sans-serif;color:#173b3d;margin:24px}'
        'table{border-collapse:collapse;width:100%}td{border:1px solid #ccd9d6;padding:7px}'
        'tr{break-inside:avoid}@media print{body{margin:0}}</style></head>'
        '<body><h1>Báo cáo vận hành MEDORA</h1><table>$rows</table></body></html>';
  }
}
