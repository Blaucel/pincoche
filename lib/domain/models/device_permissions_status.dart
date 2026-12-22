import 'package:flutter/foundation.dart';

/// Instantánea completa de permisos y ajustes del dispositivo para detección fiable.
@immutable
class DevicePermissionsStatus {
  const DevicePermissionsStatus({
    this.locationServiceEnabled = true,
    this.fineLocationGranted = true,
    this.coarseLocationGranted = true,
    this.backgroundLocationGranted = true,
    this.ignoringBatteryOptimizations = true,
    this.activityRecognitionGranted = true,
    this.notificationsGranted = true,
    this.bluetoothConnectGranted = true,
    this.hasAnyBluetoothBinding = false,
    this.isBackgroundServiceRunning = false,
    this.isPaused = false,
    this.isWebOrDemo = false,
  });

  final bool locationServiceEnabled;
  final bool fineLocationGranted;
  final bool coarseLocationGranted;
  final bool backgroundLocationGranted;
  final bool ignoringBatteryOptimizations;
  final bool activityRecognitionGranted;
  final bool notificationsGranted;
  final bool bluetoothConnectGranted;
  final bool hasAnyBluetoothBinding;
  final bool isBackgroundServiceRunning;
  final bool isPaused;
  final bool isWebOrDemo;

  /// Número de comprobaciones críticas pendientes que afectan a la detección automática.
  int get missingCriticalCount {
    if (isWebOrDemo || isPaused) return 0;
    var count = 0;
    if (!locationServiceEnabled) count++;
    if (!fineLocationGranted) count++;
    if (!backgroundLocationGranted) count++;
    if (!ignoringBatteryOptimizations) count++;
    if (!activityRecognitionGranted) count++;
    if (!notificationsGranted) count++;
    if (hasAnyBluetoothBinding && !bluetoothConnectGranted) count++;
    return count;
  }

  bool get allCriticalGranted => missingCriticalCount == 0;
}
