import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../models/operations_report.dart';
import '../services/health_record_print.dart';
import '../services/report_document_save.dart';
import '../services/report_excel.dart';

enum _RangeKind { day, week, month, year, custom }

class OperationsReportPage extends StatefulWidget {
  final List<Map<String, dynamic>> appointments;
  final VoidCallback onOpenCancelled;

  const OperationsReportPage({
    super.key,
    required this.appointments,
    required this.onOpenCancelled,
  });

  @override
  State<OperationsReportPage> createState() => _OperationsReportPageState();
}

class _OperationsReportPageState extends State<OperationsReportPage> {
  _RangeKind _kind = _RangeKind.month;
  String _scope = 'all';
  DateTime _anchor = DateTime.now();
  DateTimeRange? _custom;
  bool _busy = false;

  ReportPeriod get _period => switch (_kind) {
    _RangeKind.day => ReportPeriod.day(_anchor),
    _RangeKind.week => ReportPeriod.week(_anchor),
    _RangeKind.month => ReportPeriod.month(_anchor),
    _RangeKind.year => ReportPeriod.year(_anchor),
    _RangeKind.custom =>
      _custom == null
          ? ReportPeriod.month(_anchor)
          : ReportPeriod(
              _custom!.start,
              DateTime(
                _custom!.end.year,
                _custom!.end.month,
                _custom!.end.day + 1,
              ),
            ),
  };

  Future<void> _pickPeriod() async {
    final first = DateTime(2020);
    final last = DateTime(DateTime.now().year + 5, 12, 31);
    if (_kind == _RangeKind.custom) {
      final range = await showDateRangePicker(
        context: context,
        firstDate: first,
        lastDate: last,
        initialDateRange: _custom,
      );
      if (range != null && mounted) setState(() => _custom = range);
    } else {
      final date = await showDatePicker(
        context: context,
        initialDate: _anchor,
        firstDate: first,
        lastDate: last,
      );
      if (date != null && mounted) setState(() => _anchor = date);
    }
  }

  Future<void> _export(OperationsReport report, {required bool excel}) async {
    setState(() => _busy = true);
    try {
      if (excel) {
        final saved = await saveReportExcel(
          reportExcel(report.exportRows()),
          'bao-cao-medora.xlsx',
        );
        if (!saved) return;
      } else {
        await printDocumentHtml(
          report.toPrintHtml(),
          title: 'Báo cáo vận hành MEDORA',
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Không thể xuất báo cáo: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _money(int value) {
    final digits = value.toString();
    final result = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) result.write('.');
      result.write(digits[i]);
    }
    return '${result.toString()} đ';
  }

  Widget _metric(String label, String value, IconData icon) => ConstrainedBox(
    constraints: const BoxConstraints(minWidth: 150, maxWidth: 260),
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: const Color(0xFF087F8C)),
            const SizedBox(width: 10),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 19,
                    ),
                  ),
                  Text(label, style: const TextStyle(fontSize: 11)),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _groups(
    String title,
    Map<String, ReportGroup> groups, {
    bool showValue = false,
  }) {
    final sorted = groups.values.toList()
      ..sort((a, b) => b.total.compareTo(a.total));
    return Card(
      child: ExpansionTile(
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text('${sorted.length} nhóm'),
        children: [
          if (sorted.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Chưa có dữ liệu.'),
            ),
          for (final group in sorted)
            ListTile(
              title: Text(group.name),
              subtitle: Text(
                '${group.total} lịch · ${group.completed} đã khám'
                '${showValue ? ' · ${_money(group.value)} giá trị lịch' : ''}',
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final allRows = widget.appointments.map((data) {
      final raw = data['date'];
      return ReportAppointment(
        data,
        date: raw is Timestamp
            ? raw.toDate()
            : raw is DateTime
            ? raw
            : null,
      );
    }).toList();
    final scopedRows = switch (_scope) {
      'personal' => allRows.where((r) => !r.isEnterprise),
      'enterprise' => allRows.where((r) => r.isEnterprise),
      _ => allRows,
    };
    final personalCount = allRows
        .where((r) => !r.isEnterprise && r.date != null && _period.contains(r.date!))
        .length;
    final enterpriseCount = allRows
        .where((r) => r.isEnterprise && r.date != null && _period.contains(r.date!))
        .length;
    final report = OperationsReport(_period, scopedRows);
    final maxTrend = report.trend.values.fold<int>(1, (a, b) => a > b ? a : b);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'Báo cáo vận hành',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const Text('Thống kê theo ngày khám đã lên lịch.'),
        const SizedBox(height: 12),
        SegmentedButton<String>(
          segments: [
            ButtonSegment(
              value: 'all',
              label: Text('Tất cả · ${personalCount + enterpriseCount}'),
            ),
            ButtonSegment(
              value: 'personal',
              icon: const Icon(Icons.person_outline_rounded, size: 18),
              label: Text('Cá nhân · $personalCount'),
            ),
            ButtonSegment(
              value: 'enterprise',
              icon: const Icon(Icons.business_outlined, size: 18),
              label: Text('Doanh nghiệp · $enterpriseCount'),
            ),
          ],
          selected: {_scope},
          onSelectionChanged: (selection) =>
              setState(() => _scope = selection.first),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            DropdownButton<_RangeKind>(
              value: _kind,
              items: const [
                DropdownMenuItem(value: _RangeKind.day, child: Text('Ngày')),
                DropdownMenuItem(value: _RangeKind.week, child: Text('Tuần')),
                DropdownMenuItem(value: _RangeKind.month, child: Text('Tháng')),
                DropdownMenuItem(value: _RangeKind.year, child: Text('Năm')),
                DropdownMenuItem(
                  value: _RangeKind.custom,
                  child: Text('Khoảng tùy chọn'),
                ),
              ],
              onChanged: (value) async {
                if (value == null) return;
                setState(() => _kind = value);
                if (value == _RangeKind.custom && _custom == null) {
                  await _pickPeriod();
                }
              },
            ),
            OutlinedButton.icon(
              onPressed: _pickPeriod,
              icon: const Icon(Icons.calendar_month_outlined),
              label: Text(_period.description),
            ),
            FilledButton.icon(
              onPressed: _busy ? null : () => _export(report, excel: true),
              icon: const Icon(Icons.table_view_outlined),
              label: const Text('Xuất Excel'),
            ),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _export(report, excel: false),
              icon: const Icon(Icons.print_outlined),
              label: const Text('In / lưu PDF'),
            ),
          ],
        ),
        if (report.undatedCount > 0)
          Text(
            '${report.undatedCount} lịch thiếu ngày khám nên chưa nằm trong báo cáo.',
          ),
        const SizedBox(height: 12),
        StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('users')
              .where('role', isEqualTo: 'patient')
              .snapshots(),
          builder: (context, snapshot) => Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _metric(
                'Tài khoản bệnh nhân toàn hệ thống',
                snapshot.hasError
                    ? 'Chưa tải'
                    : snapshot.data?.docs.length.toString() ?? '…',
                Icons.people_outline,
              ),
              _metric(
                'Bệnh nhân có lịch trong kỳ',
                '${report.patients.length}',
                Icons.person_outline,
              ),
              _metric(
                'Tổng lịch',
                '${report.appointments.length}',
                Icons.event_note_outlined,
              ),
              for (final status in [
                'Chờ xác nhận',
                'Đã xác nhận',
                'Đã khám',
                'Vắng mặt',
                'Đã hủy',
                'Từ chối',
              ])
                _metric(
                  status,
                  '${report.count(status)}',
                  Icons.calendar_today_outlined,
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Giá trị đặt lịch',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
                ),
                Text(
                  'Lịch không hủy hoặc từ chối · ${_money(report.bookingValue)}',
                ),
                Text('Lịch đã khám · ${_money(report.completedValue)}'),
                const Text(
                  'Chưa có xác nhận thanh toán trong báo cáo này. Các số trên chưa phải doanh thu thực nhận.',
                  style: TextStyle(color: Colors.black54, fontSize: 12),
                ),
                Text(
                  'Lịch có mã ưu đãi · ${report.promotions.values.fold<int>(0, (a, b) => a + b)}',
                ),
              ],
            ),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Lịch khám theo thời gian',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
                ),
                if (report.trend.isEmpty) const Text('Chưa có lịch trong kỳ.'),
                for (final entry in report.trend.entries)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 72,
                          child: Text(
                            entry.key,
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                        Expanded(
                          child: LinearProgressIndicator(
                            value: entry.value / maxTrend,
                            minHeight: 9,
                          ),
                        ),
                        SizedBox(
                          width: 42,
                          child: Text(
                            '${entry.value}',
                            textAlign: TextAlign.end,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        _groups('Hoạt động theo bác sĩ', report.doctors),
        _groups('Theo chuyên khoa', report.specialties),
        _groups('Theo gói khám', report.packages, showValue: true),
        Card(
          child: ExpansionTile(
            title: const Text('Lượt dùng mã ưu đãi'),
            children: [
              if (report.promotions.isEmpty) const Text('Chưa có mã trong kỳ.'),
              for (final entry in report.promotions.entries)
                ListTile(
                  title: Text(entry.key),
                  trailing: Text('${entry.value} lịch'),
                ),
            ],
          ),
        ),
        OutlinedButton.icon(
          onPressed: widget.onOpenCancelled,
          icon: const Icon(Icons.event_busy_outlined),
          label: const Text('Quản lý lịch đã hủy'),
        ),
      ],
    );
  }
}
