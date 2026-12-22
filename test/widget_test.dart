import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app_dat_lich_cho_phong_kham_da_khoa/main.dart';

void main() {
  testWidgets('Trang chủ hiển thị dữ liệu mẫu trong widget test', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomePage(
            onBookTap: () {},
            previewSpecialties: const [
              ClinicSpecialty(id: 's1', name: 'Tim mạch'),
              ClinicSpecialty(id: 's2', name: 'Nhi khoa'),
              ClinicSpecialty(id: 's3', name: 'Nha khoa'),
            ],
            previewDoctors: const [
              ClinicDoctor(
                id: 'd1',
                name: 'BS. Nguyễn Minh Anh',
                specialtyId: 's1',
                specialty: 'Tim mạch',
                description: 'Bác sĩ chuyên khoa Tim mạch',
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('MEDORA'), findsOneWidget);
    expect(find.text('Chuyên khoa'), findsOneWidget);
    expect(find.text('Bác sĩ nổi bật'), findsOneWidget);
    expect(find.text('Tim mạch'), findsWidgets);
    expect(find.text('BS. Nguyễn Minh Anh'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
