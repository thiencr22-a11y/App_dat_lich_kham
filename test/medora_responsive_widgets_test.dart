import 'package:app_dat_lich_cho_phong_kham_da_khoa/widgets/catalog_filter_bar.dart';
import 'package:app_dat_lich_cho_phong_kham_da_khoa/widgets/medora_quick_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Truy cập nhanh hiển thị và nhận thao tác trên màn hình hẹp', (
    tester,
  ) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 320,
              child: MedoraQuickActions(
                actions: [
                  MedoraQuickAction(
                    Icons.calendar_today,
                    'Đặt lịch',
                    () => tapped = true,
                  ),
                  MedoraQuickAction(Icons.list, 'Lịch khám', () {}),
                  MedoraQuickAction(Icons.notifications, 'Thông báo', () {}),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Đặt lịch'));
    expect(tapped, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Bộ lọc gửi từ khóa và trạng thái', (tester) async {
    var search = '';
    var status = 'Tất cả';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CatalogFilterBar(
            status: status,
            onSearch: (value) => search = value,
            onStatus: (value) => status = value,
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'MEDORA');
    await tester.tap(find.text('Đang bật'));
    expect(search, 'MEDORA');
    expect(status, 'Đang bật');
  });
}
