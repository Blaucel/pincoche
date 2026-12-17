import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Descarga un archivo `.txt` directamente en el navegador Web.
Future<void> exportDebugLogTxt({
  required String text,
  required String filename,
}) async {
  final blob = web.Blob(
    <JSAny>[text.toJS].toJS,
    web.BlobPropertyBag(type: 'text/plain;charset=utf-8'),
  );
  final url = web.URL.createObjectURL(blob);
  final anchor = web.HTMLAnchorElement()
    ..href = url
    ..download = filename;
  web.document.body?.appendChild(anchor);
  anchor.click();
  anchor.remove();
  web.URL.revokeObjectURL(url);
}
