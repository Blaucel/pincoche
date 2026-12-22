import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../domain/models/parking_detection.dart';

/// Puente ligero con APIs nativas Android de optimización de batería, Bluetooth y logs.
class DeviceBridgeService {
  static const _channel = MethodChannel('com.pincoche.app/device_bridge');

  Future<bool> isIgnoringBatteryOptimizations() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return true;
    }
    try {
      final result = await _channel.invokeMethod<bool>(
        'isIgnoringBatteryOptimizations',
      );
      return result ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> requestIgnoreBatteryOptimizations() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('requestIgnoreBatteryOptimizations');
    } catch (_) {}
  }

  Future<void> openAppDetailsSettings() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('openAppDetailsSettings');
    } catch (_) {}
  }

  Future<void> openLocationSettings() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('openLocationSettings');
    } catch (_) {}
  }

  Future<void> openNotificationSettings() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('openNotificationSettings');
    } catch (_) {}
  }

  Future<Map<String, bool>?> getPermissionDiagnostics() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'getPermissionDiagnostics',
      );
      if (raw == null) return null;
      return raw.map((k, v) => MapEntry(k, v == true));
    } catch (_) {
      return null;
    }
  }

  Future<void> shareTextLog({
    required String text,
    required String filename,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('shareTextLog', {
        'text': text,
        'filename': filename,
      });
    } catch (_) {}
  }

  Future<String> getDeviceLabel() async {
    if (kIsWeb) return 'Web';
    if (defaultTargetPlatform != TargetPlatform.android) {
      return defaultTargetPlatform.name;
    }
    try {
      final label = await _channel.invokeMethod<String>('getDeviceLabel');
      if (label != null && label.trim().isNotEmpty) {
        return label.trim();
      }
    } catch (_) {}
    return 'Android';
  }

  Future<bool> requestBluetoothConnectPermission() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return false;
    }
    try {
      final status = await Permission.bluetoothConnect.request();
      return status.isGranted || status.isLimited;
    } catch (_) {
      return false;
    }
  }

  Future<List<BluetoothCarBinding>> getBondedBluetoothDevices() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const [];
    }
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>(
        'getBondedBluetoothDevices',
      );
      if (raw == null) return const [];
      return raw
          .whereType<Map<dynamic, dynamic>>()
          .map((m) => BluetoothCarBinding.fromJson(m.cast<String, dynamic>()))
          .where((b) => b.address.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }
}
