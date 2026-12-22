import 'package:app_dat_lich_cho_phong_kham_da_khoa/services/assistant_directory.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final specialties = <String, Map<String, dynamic>>{
    'eye': {'name': 'Mắt', 'isActive': true},
    'internal': {'name': 'Nội', 'isActive': true},
    'old': {'name': 'Cũ', 'isActive': false},
  };
  final doctors = <Map<String, dynamic>>[
    {'name': 'Bác sĩ A', 'specialtyId': 'eye', 'isActive': true},
    {'name': 'Bác sĩ B', 'specialtyId': 'eye', 'isActive': false},
    {'name': 'Bác sĩ C', 'specialtyId': 'internal'},
    {'name': 'Bác sĩ D', 'specialtyId': 'old'},
  ];

  test('Chỉ hiển thị bác sĩ hoạt động thuộc chuyên khoa được hỏi', () {
    final reply = buildAssistantDirectory(
      question: 'Tìm bác sĩ Mắt',
      specialties: specialties,
      doctors: doctors,
      showDoctors: true,
    )!;
    expect(reply, contains('Bác sĩ A'));
    expect(reply, isNot(contains('Bác sĩ B')));
    expect(reply, isNot(contains('Bác sĩ C')));
    expect(reply, isNot(contains('Bác sĩ D')));
  });

  test('Danh sách chuyên khoa bỏ mục ngừng hoạt động', () {
    final reply = buildAssistantDirectory(
      question: 'Chuyên khoa',
      specialties: specialties,
      doctors: doctors,
      showDoctors: false,
    )!;
    expect(reply, contains('Mắt'));
    expect(reply, isNot(contains('Cũ')));
  });

  test('Tra lịch giữ nguyên chữ hoa và dấu nối trong mã', () {
    expect(parseAppointmentLookup('Tra lịch AbC_12-XY'), 'AbC_12-XY');
    expect(parseAppointmentLookup('Tìm lịch của tôi'), isNull);
    expect(parseAppointmentLookup('Tra lịch ../users'), isNull);
  });
}
