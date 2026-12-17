import 'device_bridge_service.dart';

/// Exporta o comparte el log en texto plano usando el selector nativo en Android.
Future<void> exportDebugLogTxt({
  required String text,
  required String filename,
}) async {
  await DeviceBridgeService().shareTextLog(text: text, filename: filename);
}
