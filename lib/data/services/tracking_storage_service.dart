import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models/parking_detection.dart';
import '../../domain/models/user_avatar.dart';

/// Persistencia ligera compartida entre el isolate de UI y el servicio en segundo plano.
class TrackingStorageService {
  static const _kPausedKey = 'pincoche_tracking_paused';
  static const _kDisclosureAcceptedKey = 'pincoche_location_disclosure_ok';
  static const _kVehiclesKey = 'pincoche_cached_vehicles';
  static const _kDetectorStateKey = 'pincoche_detector_state';
  static const _kPendingConfirmKey = 'pincoche_pending_parking';
  static const _kPendingUploadsKey = 'pincoche_pending_uploads';
  static const _kMaxPendingUploads = 20;
  static const _kDebugLogKey = 'pincoche_debug_logs';
  static const _kSelectedVehicleIdKey = 'pincoche_selected_vehicle_id';
  static const _kUserAvatarKey = 'pincoche_user_avatar';
  static const _kLastUserPosKey = 'pincoche_last_user_pos';
  static const _kBtBindingsKey = 'pincoche_bt_bindings';
  static const _kBtConnectedDevicesKey = 'pincoche_bt_connected_devices';
  static const _kBtLastEventKey = 'pincoche_bt_last_event';
  static const _kWakeLockActiveKey = 'pincoche_wakelock_active';
  static const _kWakeLockRenewKey = 'pincoche_wakelock_renew_ms';
  static const _kDeviceModelKey = 'pincoche_device_model';

  Future<SharedPreferences> _prefs({bool reload = true}) async {
    final prefs = await SharedPreferences.getInstance();
    if (reload) {
      await prefs.reload();
    }
    return prefs;
  }

  Future<bool> isPaused() async {
    final prefs = await _prefs();
    return prefs.getBool(_kPausedKey) ?? false;
  }

  Future<void> setPaused(bool paused) async {
    final prefs = await _prefs(reload: false);
    await prefs.setBool(_kPausedKey, paused);
  }

  Future<bool> isDisclosureAccepted() async {
    final prefs = await _prefs(reload: false);
    return prefs.getBool(_kDisclosureAcceptedKey) ?? false;
  }

  Future<void> setDisclosureAccepted(bool accepted) async {
    final prefs = await _prefs(reload: false);
    await prefs.setBool(_kDisclosureAcceptedKey, accepted);
  }

  Future<String?> getSelectedVehicleId() async {
    final prefs = await _prefs(reload: false);
    return prefs.getString(_kSelectedVehicleIdKey);
  }

  Future<void> setSelectedVehicleId(String? vehicleId) async {
    final prefs = await _prefs(reload: false);
    if (vehicleId == null) {
      await prefs.remove(_kSelectedVehicleIdKey);
    } else {
      await prefs.setString(_kSelectedVehicleIdKey, vehicleId);
    }
  }

  Future<List<VehicleSnapshot>> loadVehicleSnapshots() async {
    final prefs = await _prefs();
    final raw = prefs.getString(_kVehiclesKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = (jsonDecode(raw) as List<dynamic>).cast<Map<String, dynamic>>();
      return list.map(VehicleSnapshot.fromJson).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveVehicleSnapshots(List<VehicleSnapshot> vehicles) async {
    final prefs = await _prefs(reload: false);
    await prefs.setString(
      _kVehiclesKey,
      jsonEncode(vehicles.map((v) => v.toJson()).toList()),
    );
  }

  Future<Map<String, dynamic>?> loadDetectorState() async {
    final prefs = await _prefs();
    final raw = prefs.getString(_kDetectorStateKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveDetectorState(Map<String, dynamic> state) async {
    final prefs = await _prefs(reload: false);
    await prefs.setString(_kDetectorStateKey, jsonEncode(state));
  }

  Future<void> clearDetectorResumeWindow() async {
    final prefs = await _prefs();
    final raw = prefs.getString(_kDetectorStateKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      decoded.remove('recent_prompted_at');
      decoded.remove('recent_prompt_candidates');
      decoded.remove('resume_driving_since');
      await prefs.setString(_kDetectorStateKey, jsonEncode(decoded));
    } catch (_) {}
  }

  Future<PendingParkingConfirmation?> loadPendingConfirmation({
    bool ignoreExpired = false,
  }) async {
    final prefs = await _prefs();
    final raw = prefs.getString(_kPendingConfirmKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final pending = PendingParkingConfirmation.fromJson(decoded);
      if (!ignoreExpired && pending.isExpired()) {
        await prefs.remove(_kPendingConfirmKey);
        return null;
      }
      return pending;
    } catch (_) {
      await prefs.remove(_kPendingConfirmKey);
      return null;
    }
  }

  Future<void> savePendingConfirmation(
    PendingParkingConfirmation? pending,
  ) async {
    final prefs = await _prefs(reload: false);
    if (pending == null) {
      await prefs.remove(_kPendingConfirmKey);
    } else {
      await prefs.setString(_kPendingConfirmKey, jsonEncode(pending.toJson()));
    }
  }

  Future<List<PendingParkingUpload>> loadPendingUploads() async {
    final prefs = await _prefs();
    final raw = prefs.getString(_kPendingUploadsKey);
    if (raw == null || raw.isEmpty) return const [];
    final list = (jsonDecode(raw) as List<dynamic>).cast<Map<String, dynamic>>();
    return list.map(PendingParkingUpload.fromJson).toList();
  }

  Future<void> savePendingUploads(List<PendingParkingUpload> uploads) async {
    final prefs = await _prefs(reload: false);
    if (uploads.isEmpty) {
      await prefs.remove(_kPendingUploadsKey);
    } else {
      await prefs.setString(
        _kPendingUploadsKey,
        jsonEncode(uploads.map((u) => u.toJson()).toList()),
      );
    }
  }

  Future<void> enqueuePendingUpload(PendingParkingUpload upload) async {
    final list = List<PendingParkingUpload>.from(await loadPendingUploads());
    list.removeWhere((item) => item.id == upload.id);
    list.add(upload);
    if (list.length > _kMaxPendingUploads) {
      list.removeRange(0, list.length - _kMaxPendingUploads);
    }
    await savePendingUploads(list);
  }

  Future<void> removePendingUpload(String id) async {
    final list = List<PendingParkingUpload>.from(await loadPendingUploads());
    final initialLength = list.length;
    list.removeWhere((item) => item.id == id);
    if (list.length != initialLength) {
      await savePendingUploads(list);
    }
  }

  Future<List<String>> loadDebugLogs() async {
    final prefs = await _prefs();
    return prefs.getStringList(_kDebugLogKey) ?? const [];
  }

  Future<void> appendDebugLog(String message) async {
    final prefs = await _prefs();
    final logs = List<String>.from(prefs.getStringList(_kDebugLogKey) ?? const []);
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp =
        '${now.year}-${two(now.month)}-${two(now.day)} '
        '${two(now.hour)}:${two(now.minute)}:${two(now.second)}';
    logs.insert(0, '[$stamp] $message');
    if (logs.length > 300) {
      logs.removeRange(300, logs.length);
    }
    await prefs.setStringList(_kDebugLogKey, logs);
  }

  Future<void> clearDebugLogs() async {
    final prefs = await _prefs(reload: false);
    await prefs.remove(_kDebugLogKey);
  }

  Future<void> setDrivingWakeLock(bool active) async {
    final prefs = await _prefs(reload: false);
    await prefs.setBool(_kWakeLockActiveKey, active);
    await prefs.setInt(
      _kWakeLockRenewKey,
      DateTime.now().millisecondsSinceEpoch,
    );
  }

  Future<String> loadDeviceLabel() async {
    final prefs = await _prefs();
    final raw = prefs.getString(_kDeviceModelKey);
    if (raw != null && raw.trim().isNotEmpty) {
      return raw.trim();
    }
    return 'Dispositivo actual';
  }

  Future<UserAvatarPreference> loadUserAvatar() async {
    final prefs = await _prefs(reload: false);
    final raw = prefs.getString(_kUserAvatarKey);
    if (raw == null || raw.isEmpty) {
      return const UserAvatarPreference();
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return UserAvatarPreference.fromJson(decoded);
      }
    } catch (_) {}
    return const UserAvatarPreference();
  }

  Future<void> saveUserAvatar(UserAvatarPreference pref) async {
    final prefs = await _prefs(reload: false);
    await prefs.setString(_kUserAvatarKey, jsonEncode(pref.toJson()));
  }

  Future<({double latitude, double longitude})?> loadLastUserPosition() async {
    final prefs = await _prefs(reload: false);
    final raw = prefs.getString(_kLastUserPosKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final lat = (decoded['lat'] as num?)?.toDouble();
        final lon = (decoded['lon'] as num?)?.toDouble();
        if (lat != null && lon != null) {
          return (latitude: lat, longitude: lon);
        }
      }
    } catch (_) {}
    return null;
  }

  Future<void> saveLastUserPosition(double latitude, double longitude) async {
    final prefs = await _prefs(reload: false);
    await prefs.setString(
      _kLastUserPosKey,
      jsonEncode({'lat': latitude, 'lon': longitude}),
    );
  }

  Future<Map<String, BluetoothCarBinding>> loadBluetoothBindings() async {
    final prefs = await _prefs();
    final raw = prefs.getString(_kBtBindingsKey);
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return const {};
      final result = <String, BluetoothCarBinding>{};
      decoded.forEach((vehicleId, value) {
        if (value is Map<String, dynamic>) {
          final binding = BluetoothCarBinding.fromJson(value);
          if (binding.address.isNotEmpty) {
            result[vehicleId] = binding;
          }
        }
      });
      return result;
    } catch (_) {
      return const {};
    }
  }

  Future<void> saveBluetoothBinding(
    String vehicleId,
    BluetoothCarBinding? binding,
  ) async {
    final current = Map<String, BluetoothCarBinding>.from(
      await loadBluetoothBindings(),
    );
    if (binding == null || binding.address.isEmpty) {
      current.remove(vehicleId);
    } else {
      current[vehicleId] = binding;
    }
    final prefs = await _prefs(reload: false);
    if (current.isEmpty) {
      await prefs.remove(_kBtBindingsKey);
    } else {
      await prefs.setString(
        _kBtBindingsKey,
        jsonEncode(current.map((k, v) => MapEntry(k, v.toJson()))),
      );
    }
  }

  Future<BluetoothRuntimeState> loadBluetoothRuntimeState() async {
    final prefs = await _prefs();
    final connectedRaw = prefs.getString(_kBtConnectedDevicesKey);
    final connected = <String>{};
    if (connectedRaw != null && connectedRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(connectedRaw);
        if (decoded is Map<String, dynamic>) {
          for (final addr in decoded.keys) {
            connected.add(addr.trim().toLowerCase());
          }
        }
      } catch (_) {}
    }

    String? lastDisconnectedAddress;
    DateTime? lastDisconnectedAt;
    final eventRaw = prefs.getString(_kBtLastEventKey);
    if (eventRaw != null && eventRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(eventRaw);
        if (decoded is Map<String, dynamic> &&
            decoded['type'] == 'disconnected') {
          final addr = (decoded['address'] as String?)?.trim().toLowerCase();
          final tsMs = (decoded['timestamp_ms'] as num?)?.toInt();
          if (addr != null && addr.isNotEmpty) {
            lastDisconnectedAddress = addr;
          }
          if (tsMs != null) {
            lastDisconnectedAt =
                DateTime.fromMillisecondsSinceEpoch(tsMs, isUtc: true);
          }
        }
      } catch (_) {}
    }

    return BluetoothRuntimeState(
      connectedAddresses: connected,
      lastDisconnectedAddress: lastDisconnectedAddress,
      lastDisconnectedAt: lastDisconnectedAt,
    );
  }

  /// Borra todos los datos locales de sesión, caché de vehículos y cola pendiente.
  Future<void> clearUserData() async {
    final prefs = await _prefs(reload: false);
    await prefs.remove(_kPausedKey);
    await prefs.remove(_kDisclosureAcceptedKey);
    await prefs.remove(_kVehiclesKey);
    await prefs.remove(_kDetectorStateKey);
    await prefs.remove(_kPendingConfirmKey);
    await prefs.remove(_kPendingUploadsKey);
    await prefs.remove(_kDebugLogKey);
    await prefs.remove(_kSelectedVehicleIdKey);
    await prefs.remove(_kUserAvatarKey);
    await prefs.remove(_kLastUserPosKey);
    await prefs.remove(_kBtBindingsKey);
    await prefs.remove(_kWakeLockActiveKey);
    await prefs.remove(_kWakeLockRenewKey);
  }
}

