import 'package:flutter_test/flutter_test.dart';
import 'package:app_dat_lich_cho_phong_kham_da_khoa/models/health_visit_record.dart';

void main() {
  test('parses stored date formats and rejects invalid dates', () {
    expect(
      HealthVisitRecord.parseVisitDate('2026-12-18'),
      DateTime(2026, 12, 18),
    );
    expect(
      HealthVisitRecord.parseVisitDate('18/12/2026'),
      DateTime(2026, 12, 18),
    );
    expect(HealthVisitRecord.parseVisitDate('31/02/2026'), isNull);
    expect(HealthVisitRecord.parseVisitDate(''), isNull);
  });

  test('keeps family records grouped separately from the account holder', () {
    const self = HealthVisitRecord('a', {'patientProfileId': 'self'});
    const family = HealthVisitRecord('b', {'patientProfileId': 'family-1'});
    const legacy = HealthVisitRecord('c', {
      'patientName': 'Nguyễn An',
      'patientRelationship': 'Mẹ',
    });
    expect(self.subjectKey, 'self');
    expect(family.subjectKey, 'family-1');
    expect(legacy.subjectKey, 'legacy:Nguyễn An:Mẹ');
  });

  test('prints recorded values as text in the document', () {
    const record = HealthVisitRecord('a', {
      'patientName': 'An & Bình',
      'diagnosis': '<ghi nhận>',
      'prescription': 'Dòng 1\nDòng 2',
    });
    final html = record.toPrintHtml();
    expect(html, contains('An &amp; Bình'));
    expect(html, contains('&lt;ghi nhận&gt;'));
    expect(html, contains('Dòng 1'));
  });
}
