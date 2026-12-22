import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'report_document_save_stub.dart'
    if (dart.library.js_interop) 'report_document_save_web.dart'
    as platform;

Future<bool> saveReportExcel(Uint8List bytes, String name) async {
  if (kIsWeb) return platform.saveExcel(bytes, name);
  if (defaultTargetPlatform == TargetPlatform.android) {
    return await const MethodChannel('medora/document_save')
            .invokeMethod<bool>('saveExcel', {'bytes': bytes, 'name': name}) ??
        false;
  }
  throw UnsupportedError('Nền tảng này chưa hỗ trợ lưu báo cáo Excel.');
}
