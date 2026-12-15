import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:math';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Abre el selector de archivos del navegador, recorta en cuadrado y comprime a JPEG `256x256`.
Future<Uint8List?> pickLocalAvatarPhotoBytes() {
  final completer = Completer<Uint8List?>();
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = 'image/*';

  void finish(Uint8List? bytes) {
    if (!completer.isCompleted) {
      completer.complete(bytes);
    }
  }

  input.addEventListener(
    'cancel',
    ((web.Event _) => finish(null)).toJS,
  );

  input.addEventListener(
    'change',
    ((web.Event _) {
      final file = input.files?.item(0);
      if (file == null) {
        finish(null);
        return;
      }

      final reader = web.FileReader();
      reader.addEventListener(
        'error',
        ((web.Event _) => finish(null)).toJS,
      );
      reader.addEventListener(
        'load',
        ((web.Event _) {
          final dataUrl = reader.result?.dartify() as String?;
          if (dataUrl == null || dataUrl.isEmpty) {
            finish(null);
            return;
          }

          final img = web.HTMLImageElement();
          img.addEventListener(
            'error',
            ((web.Event _) => finish(null)).toJS,
          );
          img.addEventListener(
            'load',
            ((web.Event _) {
              try {
                final side = min(img.naturalWidth, img.naturalHeight);
                if (side <= 0) {
                  finish(null);
                  return;
                }
                final sx = (img.naturalWidth - side) / 2.0;
                final sy = (img.naturalHeight - side) / 2.0;
                final canvas = web.HTMLCanvasElement()
                  ..width = 256
                  ..height = 256;
                final ctx = canvas.context2D;
                ctx.drawImage(img, sx, sy, side, side, 0, 0, 256, 256);
                final encoded = canvas.toDataURL('image/jpeg', 0.82.toJS);
                final commaIdx = encoded.indexOf(',');
                if (commaIdx < 0) {
                  finish(null);
                  return;
                }
                finish(base64Decode(encoded.substring(commaIdx + 1)));
              } catch (_) {
                finish(null);
              }
            }).toJS,
          );
          img.src = dataUrl;
        }).toJS,
      );
      reader.readAsDataURL(file);
    }).toJS,
  );

  input.click();
  return completer.future;
}
