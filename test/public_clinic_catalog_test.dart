import 'package:app_dat_lich_cho_phong_kham_da_khoa/services/public_clinic_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 18);

  test('Danh mục hiển thị giá và bỏ ưu đãi hết hạn hoặc hết lượt', () {
    final catalog = PublicClinicCatalog.fromData({
      'Gói khám': [
        {'name': 'Gói cơ bản', 'price': 2000000, 'isActive': true},
        {'name': 'Gói cũ', 'isActive': false},
      ],
      'Ưu đãi': [
        {
          'name': 'Ưu đãi mới',
          'code': 'MEDORA10',
          'isActive': true,
          'startsAt': now.subtract(const Duration(days: 1)),
          'endsAt': now.add(const Duration(days: 1)),
          'discountType': 'percent',
          'discountValue': 10,
        },
        {
          'name': 'Hết hạn',
          'isActive': true,
          'startsAt': now.subtract(const Duration(days: 2)),
          'endsAt': now.subtract(const Duration(days: 1)),
        },
        {
          'name': 'Hết lượt',
          'isActive': true,
          'startsAt': now,
          'endsAt': now,
          'usageLimit': 10,
          'usedCount': 10,
        },
      ],
    }, now);
    expect(catalog.context, contains('2.000.000 đ'));
    expect(catalog.context, contains('MEDORA10'));
    expect(catalog.context, isNot(contains('Gói cũ')));
    expect(catalog.context, isNot(contains('Hết hạn')));
    expect(catalog.context, isNot(contains('Hết lượt')));
    expect(catalog.serviceReply('Có mã giảm giá nào?'), contains('MEDORA10'));
  });

  test('Phân biệt dữ liệu không tải được với danh mục rỗng', () {
    final catalog = PublicClinicCatalog.fromData({
      'Gói khám': null,
      'Ưu đãi': [],
    }, now);
    expect(catalog.serviceReply('Giá gói khám'), contains('Chưa tải được'));
    expect(catalog.serviceReply('Khuyến mãi'), contains('Hiện chưa có'));
  });
}
