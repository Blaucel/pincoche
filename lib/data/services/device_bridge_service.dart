import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../domain/models/parking_detection.dart';

/// Puente ligero con APIs nativas Android de optimización de batería y Bluetooth clásico.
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
