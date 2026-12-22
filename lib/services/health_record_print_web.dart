import 'dart:async';
import 'dart:js_interop';

@JS('document')
external _Document get _document;

extension type _Document._(JSObject _) implements JSObject {
  external _Frame createElement(JSString tag);
  external _Element? get body;
}

extension type _Element._(JSObject _) implements JSObject {
  external void setAttribute(JSString name, JSString value);
  external _Element appendChild(_Element child);
  external void remove();
}

extension type _Frame._(JSObject _) implements _Element {
  external set srcdoc(JSString value);
  external set onload(JSFunction? callback);
  external _PrintWindow? get contentWindow;
}

extension type _PrintWindow._(JSObject _) implements JSObject {
  external void print();
}

Future<void> printHealthHtml(String content) async {
  final frame = _document.createElement('iframe'.toJS);
  frame.setAttribute(
    'style'.toJS,
    'position:fixed;width:1px;height:1px;right:0;bottom:0'.toJS,
  );
  final loaded = Completer<void>();
  frame.onload = ((JSAny? _) {
    if (!loaded.isCompleted) loaded.complete();
  }).toJS;
  frame.srcdoc = content.toJS;
  final body = _document.body;
  if (body == null) throw StateError('Trang in chưa sẵn sàng.');
  body.appendChild(frame);
  try {
    await loaded.future.timeout(const Duration(seconds: 15));
    frame.contentWindow?.print();
    Future<void>.delayed(const Duration(minutes: 2), () => frame.remove());
  } catch (_) {
    frame.remove();
    rethrow;
  }
}
