import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/health_visit_record.dart';
import 'health_record_print_stub.dart'
    if (dart.library.js_interop) 'health_record_print_web.dart'
    as platform;

Future<void> printHealthRecord(HealthVisitRecord record) async {
  await printDocumentHtml(record.toPrintHtml(), title: 'Phiếu khám MEDORA');
}

Future<void> printDocumentHtml(String html, {required String title}) async {
  if (kIsWeb) {
    await platform.printHealthHtml(html);
  } else if (defaultTargetPlatform == TargetPlatform.android) {
    await const MethodChannel('medora/health_print')
        .invokeMethod<void>('print', {'html': html, 'title': title});
  } else {
    throw UnsupportedError('Nền tảng này chưa hỗ trợ in phiếu khám.');
  }
}
