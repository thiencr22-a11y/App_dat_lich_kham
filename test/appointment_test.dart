import 'package:flutter_test/flutter_test.dart';
import 'package:app_dat_lich_cho_phong_kham_da_khoa/main.dart';

void main() {
  test('Appointment.fromFirestore reads appointment fields', () {
    final appointment = Appointment.fromFirestore('appointment-001', {
      'patientName': 'Nguyen Van A',
      'phone': '0900000000',
      'specialty': 'Tim mạch',
      'specialtyId': 'specialty-001',
      'doctor': 'BS. Nguyễn Minh Anh',
      'doctorId': 'doctor-001',
      'date': '05/11/2026',
      'time': '09:00',
      'note': 'Khám định kỳ',
      'status': 'Chờ xác nhận',
    });

    expect(appointment.id, 'appointment-001');
    expect(appointment.patientName, 'Nguyen Van A');
    expect(appointment.phone, '0900000000');
    expect(appointment.specialty, 'Tim mạch');
    expect(appointment.specialtyId, 'specialty-001');
    expect(appointment.doctor, 'BS. Nguyễn Minh Anh');
    expect(appointment.doctorId, 'doctor-001');
    expect(appointment.date, '05/11/2026');
    expect(appointment.time, '09:00');
    expect(appointment.note, 'Khám định kỳ');
    expect(appointment.status, 'Chờ xác nhận');
  });
}
