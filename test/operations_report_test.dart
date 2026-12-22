import 'package:flutter_test/flutter_test.dart';
import 'package:app_dat_lich_cho_phong_kham_da_khoa/models/operations_report.dart';
import 'package:app_dat_lich_cho_phong_kham_da_khoa/services/report_excel.dart';

void main() {
  test('periods use inclusive start and exclusive end', () {
    final week = ReportPeriod.week(DateTime(2026, 12, 18));
    expect(week.start, DateTime(2026, 12, 14));
    expect(week.contains(DateTime(2026, 12, 20)), isTrue);
    expect(week.contains(DateTime(2026, 12, 21)), isFalse);
    expect(ReportPeriod.month(DateTime(2026, 12)).endExclusive, DateTime(2027));
  });

  test('reports booking value separately from cancelled appointments', () {
    final report = OperationsReport(ReportPeriod.month(DateTime(2026, 12)), [
      ReportAppointment({
        'dateKey': '2026-12-18',
        'status': 'Đã khám',
        'patientId': 'p1',
        'examPackagePrice': 2000000,
        'promotionCode': 'SAVE',
        'promotionFinalAmount': 1900000,
        'doctorId': 'd1',
        'doctor': 'Bác sĩ A',
      }),
      ReportAppointment({
        'dateKey': '2026-12-19',
        'status': 'Đã hủy',
        'patientId': 'p1',
        'examPackagePrice': 1000000,
      }),
      ReportAppointment({'dateKey': '2027-01-01', 'status': 'Đã khám'}),
      ReportAppointment({'status': 'Chờ xác nhận'}),
    ]);
    expect(report.appointments.length, 2);
    expect(report.patients.length, 1);
    expect(report.bookingValue, 1900000);
    expect(report.completedValue, 1900000);
    expect(report.promotions['SAVE'], 1);
    expect(report.undatedCount, 1);
    expect(report.doctors['d1']!.completed, 1);
  });

  test('Excel export is an Open XML ZIP archive', () {
    final bytes = reportExcel([
      ['Báo cáo', 12],
      ['A & B', '<C>'],
    ]);
    expect(bytes.take(4), [0x50, 0x4b, 0x03, 0x04]);
    expect(bytes.length, greaterThan(500));
  });
}
