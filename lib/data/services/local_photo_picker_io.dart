import 'package:flutter/services.dart';

const MethodChannel _kPhotoPickerChannel = MethodChannel(
  'com.pincoche.app/photo_picker',
);

/// Abre el selector nativo de imágenes en Android y devuelve los bytes JPEG redimensionados (o `null` si se cancela).
Future<Uint8List?> pickLocalAvatarPhotoBytes() async {
  try {
    return await _kPhotoPickerChannel.invokeMethod<Uint8List>(
      'pickAvatarPhoto',
    );
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}
