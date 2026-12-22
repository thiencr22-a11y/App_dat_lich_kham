import 'package:flutter_test/flutter_test.dart';
import 'package:app_dat_lich_cho_phong_kham_da_khoa/models/enterprise_booking.dart';

void main() {
  test('employee data round trips with booking details', () {
    const employee = EnterpriseEmployee(
      fullName: 'Nguyễn An',
      phone: '',
      employeeCode: 'NV01',
      specialtyId: 'cardiology',
      specialty: 'Tim mạch',
      packageId: 'basic',
      packageName: 'Gói cơ bản',
      dateKey: '2026-12-18',
      date: '18/12/2026',
      time: '09:00',
    );
    final restored = EnterpriseEmployee.fromMap('employee-1', employee.toMap());
    expect(restored.id, 'employee-1');
    expect(restored.fullName, employee.fullName);
    expect(restored.packageId, employee.packageId);
    expect(restored.dateKey, employee.dateKey);
    expect(restored.status, 'pending');
  });

  test('employees have distinct patient identities', () {
    expect(
      enterprisePatientId('booking', 'a'),
      isNot(enterprisePatientId('booking', 'b')),
    );
    expect(
      enterprisePatientId('booking', 'a'),
      enterprisePatientId('booking', 'a'),
    );
  });
}
