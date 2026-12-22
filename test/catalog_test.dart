import 'package:flutter_test/flutter_test.dart';
import 'package:app_dat_lich_cho_phong_kham_da_khoa/main.dart';

void main() {
  test('ClinicSpecialty.fromFirestore reads specialty fields', () {
    final specialty = ClinicSpecialty.fromFirestore('specialty-001', {
      'name': 'Tim mạch',
      'description': 'Khám và tư vấn tim mạch',
      'isActive': true,
    });

    expect(specialty.id, 'specialty-001');
    expect(specialty.name, 'Tim mạch');
    expect(specialty.description, 'Khám và tư vấn tim mạch');
    expect(specialty.isActive, isTrue);
  });

  test('ClinicDoctor.fromFirestore reads doctor and specialty IDs', () {
    final doctor = ClinicDoctor.fromFirestore('doctor-001', {
      'name': 'BS. Nguyễn Minh Anh',
      'specialtyId': 'specialty-001',
      'specialty': 'Tim mạch',
      'phone': '0900000002',
      'email': 'bacsi.test01@example.com',
      'description': 'Bác sĩ chuyên khoa Tim mạch',
      'isActive': true,
    });

    expect(doctor.id, 'doctor-001');
    expect(doctor.name, 'BS. Nguyễn Minh Anh');
    expect(doctor.specialtyId, 'specialty-001');
    expect(doctor.specialty, 'Tim mạch');
    expect(doctor.isActive, isTrue);
  });
}
