import 'dart:js_interop';
import 'dart:typed_data';

@JS('Blob')
extension type _Blob._(JSObject _) implements JSObject {
  external factory _Blob(JSArray<JSAny?> parts);
}

@JS('document')
external _Document get _document;

@JS('URL.createObjectURL')
external JSString _createUrl(_Blob blob);

@JS('URL.revokeObjectURL')
external void _revokeUrl(JSString url);

extension type _Document._(JSObject _) implements JSObject {
  external _Anchor createElement(JSString tag);
  external _Element? get body;
}

extension type _Element._(JSObject _) implements JSObject {
  external void appendChild(_Anchor child);
}

extension type _Anchor._(JSObject _) implements JSObject {
  external set href(JSString value);
  external set download(JSString value);
  external void click();
  external void remove();
}

Future<bool> saveExcel(Uint8List bytes, String name) async {
  final url = _createUrl(_Blob([bytes.toJS].toJS));
  final anchor = _document.createElement('a'.toJS)
    ..href = url
    ..download = name.toJS;
  try {
    _document.body?.appendChild(anchor);
    anchor.click();
  } finally {
    anchor.remove();
    Future<void>.delayed(const Duration(seconds: 5), () => _revokeUrl(url));
  }
  return true;
}
