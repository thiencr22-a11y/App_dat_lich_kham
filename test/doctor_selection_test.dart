import 'package:flutter_test/flutter_test.dart';
import 'package:app_dat_lich_cho_phong_kham_da_khoa/main.dart';

void main() {
  final doctorA = <String, dynamic>{'id': 'a', 'count': 3, 'capacity': 5};
  final doctorB = <String, dynamic>{'id': 'b', 'count': 1, 'capacity': 5};

  test('automatic assignment chooses the lower utilization', () {
    expect(chooseBookingDoctor([doctorA, doctorB])['id'], 'b');
  });

  test('manual assignment keeps the requested doctor', () {
    expect(
      chooseBookingDoctor([doctorA, doctorB], selectedDoctorId: 'a')['id'],
      'a',
    );
  });

  test('manual assignment never falls back when the doctor is unavailable', () {
    expect(
      () => chooseBookingDoctor([doctorB], selectedDoctorId: 'a'),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          'SELECTED_DOCTOR_UNAVAILABLE',
        ),
      ),
    );
  });

  test('automatic assignment rejects an empty set of available doctors', () {
    expect(() => chooseBookingDoctor([]), throwsStateError);
  });
}
