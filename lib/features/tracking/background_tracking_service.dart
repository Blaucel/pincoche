import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_activity_recognition/flutter_activity_recognition.dart' as ar;
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:geolocator/geolocator.dart';

import '../../core/config/app_config.dart';
import '../../core/utils/geo_utils.dart';
import '../../data/repositories/debug_log_repository.dart';
import '../../data/repositories/group_repository.dart';
import '../../data/repositories/parking_repository.dart';
import '../../data/services/notification_service.dart';
import '../../data/services/reverse_geocoding_service.dart';
import '../../data/services/supabase_service.dart';
import '../../data/services/tracking_storage_service.dart';
import '../../domain/models/parking_detection.dart';
import '../../domain/models/parking_location.dart';
import '../../domain/use_cases/parking_detector_engine.dart';

/// Modos de consumo energético para el flujo GPS en segundo plano.
enum GpsPowerMode { lowPower, highAccuracy }

/// Determina el nivel de precisión GPS óptimo según el estado del detector y el sensor de movimiento.
GpsPowerMode desiredGpsPowerMode({
  required ParkingTrackerState state,
  required MotionHint motionHint,
}) {
  if (state != ParkingTrackerState.idleAway ||
      motionHint == MotionHint.inVehicle) {
    return GpsPowerMode.highAccuracy;
  }
  return GpsPowerMode.lowPower;
}

/// Construye la configuración Android de geolocalización correspondiente a [mode].
AndroidSettings buildAndroidLocationSettings(GpsPowerMode mode) {
  return switch (mode) {
    GpsPowerMode.lowPower => AndroidSettings(
      accuracy: LocationAccuracy.medium,
      distanceFilter: 25,
      intervalDuration: const Duration(seconds: 20),
    ),
    GpsPowerMode.highAccuracy => AndroidSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 0,
      intervalDuration: const Duration(seconds: 4),
    ),
  };
}

/// Comprueba si otro miembro del grupo ya registró un aparcamiento reciente
/// para alguno de los vehículos candidatos cerca de [pending] (viaje compartido).
bool isPendingSatisfiedByParkings({
  required PendingParkingConfirmation pending,
  required List<ParkingLocation> recentParkings,
  Duration maxWindow = const Duration(minutes: 10),
}) {
  final candidateIds = pending.candidateVehicles.map((v) => v.id).toSet();
  for (final loc in recentParkings) {
    if (!candidateIds.contains(loc.vehicleId)) continue;
    final delta = loc.parkedAt.difference(pending.parkedAt).abs();
    if (delta <= maxWindow &&
        GeoUtils.distanceMeters(
              pending.latitude,
              pending.longitude,
              loc.latitude,
              loc.longitude,
            ) <=
            120.0) {
      return true;
    }
  }
  return false;
}

/// Descarta de [pending.candidateVehicles] aquellos coches que otro familiar
/// haya movido y aparcado a > 150 m después de que comenzara el trayecto.
List<VehicleSnapshot> filterMovedPartnerCandidates({
  required PendingParkingConfirmation pending,
  required Map<String, List<ParkingLocation>> recentByVehicle,
}) {
  final tripStart = pending.tripStartedAt;
  if (pending.candidateVehicles.length <= 1 || tripStart == null) {
    return pending.candidateVehicles;
  }

  final remaining = <VehicleSnapshot>[];
  for (final v in pending.candidateVehicles) {
    final latest = (recentByVehicle[v.id] ?? const []).firstOrNull;
    if (latest != null &&
        latest.parkedAt.isAfter(tripStart) &&
        v.lastLatitude != null &&
        v.lastLongitude != null) {
      final movedFromStart = GeoUtils.distanceMeters(
        v.lastLatitude!,
        v.lastLongitude!,
        latest.latitude,
        latest.longitude,
      );
      final distFromMyStop = GeoUtils.distanceMeters(
        pending.latitude,
        pending.longitude,
        latest.latitude,
        latest.longitude,
      );
      if (movedFromStart > 150.0 && distFromMyStop > 150.0) {
        continue;
      }
    }
    remaining.add(v);
  }

  return remaining.isEmpty ? pending.candidateVehicles : remaining;
}

/// Combina instantáneas de vehículos con los dispositivos Bluetooth locales vinculados.
List<VehicleSnapshot> mergeBluetoothBindings(
  List<VehicleSnapshot> snapshots,
  Map<String, BluetoothCarBinding> bindings,
) {
  if (bindings.isEmpty) return snapshots;
  return snapshots.map((v) {
    final bt = bindings[v.id];
    if (bt == null || bt.address.isEmpty) return v;
    return v.copyWith(
      bluetoothAddress: bt.address,
      bluetoothName: bt.name,
    );
  }).toList();
}

/// Reintenta subir en orden los aparcamientos en cola offline, deteniéndose al primer fallo.
Future<List<PendingParkingUpload>> flushPendingParkingUploads({
  required TrackingStorageService storage,
  required Future<void> Function(PendingParkingUpload upload) uploader,
}) async {
  final pending = await storage.loadPendingUploads();
  if (pending.isEmpty) return const [];

  final uploaded = <PendingParkingUpload>[];
  for (final item in pending) {
    try {
      await uploader(item);
      await storage.removePendingUpload(item.id);
      uploaded.add(item);
    } catch (_) {
      break;
    }
  }
  return uploaded;
}

List<VehicleSnapshot> _applyPendingUploadsToSnapshots(
  List<VehicleSnapshot> snapshots,
  List<PendingParkingUpload> pendingUploads,
) {
  if (pendingUploads.isEmpty) return snapshots;
  final latestPendingByVehicle = <String, PendingParkingUpload>{};
  for (final upload in pendingUploads) {
    final prev = latestPendingByVehicle[upload.vehicleId];
    if (prev == null || upload.parkedAt.isAfter(prev.parkedAt)) {
      latestPendingByVehicle[upload.vehicleId] = upload;
    }
  }
  return snapshots.map((v) {
    final pending = latestPendingByVehicle[v.id];
    if (pending == null) return v;
    return VehicleSnapshot(
      id: v.id,
      name: v.name,
      colorHex: v.colorHex,
      iconKey: v.iconKey,
      lastLatitude: pending.latitude,
      lastLongitude: pending.longitude,
      bluetoothAddress: v.bluetoothAddress,
      bluetoothName: v.bluetoothName,
    );
  }).toList();
}

@pragma('vm:entry-point')
Future<bool> onIosBackgroundTracking(ServiceInstance service) async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  return true;
}

@pragma('vm:entry-point')
Future<void> onBackgroundTrackingStart(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();
  WidgetsFlutterBinding.ensureInitialized();

  final storage = TrackingStorageService();
  await NotificationService.initialize();
  var supabaseReady = await SupabaseService.initialize(
    isBackgroundIsolate: true,
  );

  Future<bool> ensureSupabaseReady() async {
    if (!supabaseReady) {
      try {
        supabaseReady = await SupabaseService.initialize(
          isBackgroundIsolate: true,
        );
      } catch (_) {}
    }
    if (!supabaseReady) return false;
    return await SupabaseService.ensureFreshSession();
  }

  if (await storage.isPaused()) {
    await storage.appendDebugLog('Servicio detenido: De viaje (pausado).');
    await service.stopSelf();
    return;
  }

  var locationPermLabel = 'unknown';
  try {
    final perm = await Geolocator.checkPermission();
    locationPermLabel = perm.name;
    if (perm != LocationPermission.always &&
        perm != LocationPermission.whileInUse) {
      await storage.appendDebugLog(
        'Servicio detenido: sin permiso de ubicación ($locationPermLabel).',
      );
      await service.stopSelf();
      return;
    }
  } catch (_) {
    await storage.appendDebugLog(
      'Servicio detenido: no se pudo verificar el permiso de ubicación.',
    );
    await service.stopSelf();
    return;
  }

  final deviceLabel = await storage.loadDeviceLabel();
  final engine = ParkingDetectorEngine();
  final geocoder = ReverseGeocodingService();
  final savedState = await storage.loadDetectorState();
  if (savedState != null) {
    engine.restoreFromJson(savedState);
  }

  var cachedVehicles = mergeBluetoothBindings(
    await storage.loadVehicleSnapshots(),
    await storage.loadBluetoothBindings(),
  );
  var latestMotion = MotionHint.unknown;
  var isPaused = false;
  var stopped = false;
  var hasPendingConfirmationFlag =
      (await storage.loadPendingConfirmation()) != null;

  GpsPowerMode? activePowerMode;
  var isSwitchingStream = false;
  DateTime? lastVehicleSyncAt;
  var isRefreshingVehicles = false;
  DateTime? lastQueueFlushAt;
  var isFlushingQueue = false;
  DateTime? lastPendingRemoteCheckAt;
  DateTime? lastHeartbeatAt;
  DateTime? lastLogSyncAt;
  var isSyncingLogs = false;
  var activityPermLabel = 'unknown';
  Position? lastKnownPosition;

  StreamSubscription<Position>? positionSub;
  StreamSubscription<ar.Activity>? activitySub;
  Timer? periodicSyncTimer;
  Timer? stationaryTimer;

  Future<void> syncWakeLock() async {
    final hold =
        !stopped &&
        !isPaused &&
        (engine.state == ParkingTrackerState.driving ||
            engine.state == ParkingTrackerState.parkingCandidate ||
            engine.hasActiveBluetoothTrip);
    await storage.setDrivingWakeLock(hold);
  }

  Future<void> syncLogsToSupabase({bool force = false}) async {
    if (isSyncingLogs || !await ensureSupabaseReady()) return;
    if (SupabaseService.client.auth.currentUser == null) return;
    final last = lastLogSyncAt;
    if (!force &&
        last != null &&
        DateTime.now().difference(last) < const Duration(minutes: 5)) {
      return;
    }
    isSyncingLogs = true;
    try {
      final lines = await storage.loadDebugLogs();
      if (lines.isNotEmpty) {
        await DebugLogRepository().upsertDeviceLogs(
          deviceLabel: deviceLabel,
          appVersion: AppConfig.defaultVersion,
          lines: lines,
        );
        lastLogSyncAt = DateTime.now();
      }
    } catch (_) {
    } finally {
      isSyncingLogs = false;
    }
  }

  Future<void> stopAll() async {
    stopped = true;
    periodicSyncTimer?.cancel();
    periodicSyncTimer = null;
    stationaryTimer?.cancel();
    stationaryTimer = null;
    await positionSub?.cancel();
    positionSub = null;
    await activitySub?.cancel();
    activitySub = null;
    await storage.setDrivingWakeLock(false);
    await syncLogsToSupabase(force: true);
    geocoder.dispose();
    await service.stopSelf();
  }

  late final Future<void> Function(GpsPowerMode next) ensureGpsMode;
  late final void Function() syncStationaryWatchdog;
  late final Future<void> Function(TrackerEffect effect) handleTrackerEffect;

  Future<void> refreshVehiclesFromSupabase({
    Duration minInterval = const Duration(minutes: 15),
    bool force = false,
  }) async {
    if (isRefreshingVehicles || stopped || isPaused) return;
    if (!await ensureSupabaseReady()) return;
    if (SupabaseService.client.auth.currentUser == null) return;
    final last = lastVehicleSyncAt;
    if (!force && last != null && DateTime.now().difference(last) < minInterval) {
      return;
    }

    isRefreshingVehicles = true;
    try {
      final groupRepo = GroupRepository();
      final groups = await groupRepo.fetchMyGroups();
      final groupIds = groups.map((g) => g.id).toList();
      final vehicles = await groupRepo.fetchVehiclesForGroups(groupIds);
      final vehicleIds = vehicles.map((v) => v.id).toList();
      final parkings = await ParkingRepository().fetchRecentParkings(vehicleIds);

      var snapshots = vehicles.map((v) {
        final list = parkings[v.id] ?? const [];
        final latest = list.isEmpty ? null : list.first;
        return VehicleSnapshot(
          id: v.id,
          name: v.name,
          colorHex: v.colorHex,
          iconKey: v.iconKey,
          lastLatitude: latest?.latitude,
          lastLongitude: latest?.longitude,
        );
      }).toList();

      final pendingUploads = await storage.loadPendingUploads();
      snapshots = _applyPendingUploadsToSnapshots(snapshots, pendingUploads);
      final btBindings = await storage.loadBluetoothBindings();
      snapshots = mergeBluetoothBindings(snapshots, btBindings);

      cachedVehicles = snapshots;
      lastVehicleSyncAt = DateTime.now();
      await storage.saveVehicleSnapshots(snapshots);

      final hasBtBindings = cachedVehicles.any(
        (v) => (v.bluetoothAddress ?? '').isNotEmpty,
      );
      if (engine.tryAttachRetroactiveTrip(
        vehicles: cachedVehicles,
        motionHint: latestMotion,
        now: DateTime.now().toUtc(),
        bluetoothMonitoringActive: hasBtBindings,
      )) {
        await storage.saveDetectorState(engine.toJson());
        await storage.appendDebugLog(
          'Relevo de conductor detectado: trayecto enganchado tras actualizar caché.',
        );
        syncStationaryWatchdog();
        unawaited(
          ensureGpsMode(
            desiredGpsPowerMode(
              state: engine.state,
              motionHint: latestMotion,
            ),
          ),
        );
      }

      await storage.appendDebugLog(
        'Sincronización en segundo plano: ${snapshots.length} vehículos actualizados.',
      );
    } catch (_) {
      // Sin conexión o error temporal; mantenemos la caché local.
    } finally {
      isRefreshingVehicles = false;
    }
  }

  Future<void> flushQueueIfNeeded({bool force = false}) async {
    if (isFlushingQueue || stopped || isPaused) return;
    if (!await ensureSupabaseReady()) return;
    if (SupabaseService.client.auth.currentUser == null) return;
    final last = lastQueueFlushAt;
    if (!force &&
        last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 30)) {
      return;
    }

    isFlushingQueue = true;
    lastQueueFlushAt = DateTime.now();
    try {
      final uploaded = await flushPendingParkingUploads(
        storage: storage,
        uploader: (item) => ParkingRepository().recordParking(
          vehicleId: item.vehicleId,
          latitude: item.latitude,
          longitude: item.longitude,
          accuracyM: item.accuracyM,
          source: ParkingSource.fromString(item.source),
          parkedAt: item.parkedAt,
        ),
      );
      for (final item in uploaded) {
        await storage.appendDebugLog(
          'Cola offline sincronizada: ${item.vehicleName}',
        );
        await NotificationService.showAutoParkedNotice(item.vehicleName);
        service.invoke('parkingUpdated', {'vehicleId': item.vehicleId});
      }
    } finally {
      isFlushingQueue = false;
    }
  }

  Future<void> updateCachedVehiclePosition({
    required String vehicleId,
    required double latitude,
    required double longitude,
  }) async {
    cachedVehicles = cachedVehicles
        .map(
          (v) => v.id == vehicleId
              ? VehicleSnapshot(
                  id: v.id,
                  name: v.name,
                  colorHex: v.colorHex,
                  iconKey: v.iconKey,
                  lastLatitude: latitude,
                  lastLongitude: longitude,
                  bluetoothAddress: v.bluetoothAddress,
                  bluetoothName: v.bluetoothName,
                )
              : v,
        )
        .toList();
    await storage.saveVehicleSnapshots(cachedVehicles);
  }

  Future<Map<String, List<ParkingLocation>>> fetchCandidateRecentParkings(
    List<VehicleSnapshot> candidates,
  ) async {
    if (!await ensureSupabaseReady() ||
        SupabaseService.client.auth.currentUser == null ||
        candidates.isEmpty) {
      return const {};
    }
    try {
      return await ParkingRepository().fetchRecentParkings(
        candidates.map((v) => v.id).toList(),
      );
    } catch (_) {
      return const {};
    }
  }

  Future<void> checkActivePendingStatus() async {
    final pending = await storage.loadPendingConfirmation();
    if (pending == null) {
      if (hasPendingConfirmationFlag) {
        hasPendingConfirmationFlag = false;
        await NotificationService.cancelAmbiguousPrompt();
        service.invoke('pendingConfirmationCleared');
      }
      return;
    }

    final now = DateTime.now();
    if (lastPendingRemoteCheckAt != null &&
        now.difference(lastPendingRemoteCheckAt!) < const Duration(seconds: 60)) {
      return;
    }
    lastPendingRemoteCheckAt = now;

    final recentByVehicle = await fetchCandidateRecentParkings(
      pending.candidateVehicles,
    );
    if (recentByVehicle.isEmpty) return;

    final flat = recentByVehicle.values.expand((e) => e).toList();
    if (isPendingSatisfiedByParkings(pending: pending, recentParkings: flat)) {
      hasPendingConfirmationFlag = false;
      engine.clearResumeWindow();
      await storage.saveDetectorState(engine.toJson());
      await storage.savePendingConfirmation(null);
      await NotificationService.cancelAmbiguousPrompt();
      await storage.appendDebugLog(
        'Notificación autocancelada: un familiar ya registró el aparcamiento.',
      );
      service.invoke('pendingConfirmationCleared');
    }
  }

  handleTrackerEffect = (TrackerEffect effect) async {
    switch (effect) {
      case TrackerNoEffect():
        break;
      case TrackerAutoParkedEffect():
        await storage.appendDebugLog(
          'Aparcamiento automático confirmado: ${effect.vehicleName}',
        );
        await updateCachedVehiclePosition(
          vehicleId: effect.vehicleId,
          latitude: effect.latitude,
          longitude: effect.longitude,
        );
        final pendingUpload = PendingParkingUpload(
          id: '${effect.vehicleId}_${effect.parkedAt.toUtc().millisecondsSinceEpoch}',
          vehicleId: effect.vehicleId,
          vehicleName: effect.vehicleName,
          latitude: effect.latitude,
          longitude: effect.longitude,
          accuracyM: effect.accuracyM,
          source: ParkingSource.auto.value,
          parkedAt: effect.parkedAt,
        );
        if (await ensureSupabaseReady() &&
            SupabaseService.client.auth.currentUser != null) {
          try {
            await ParkingRepository().recordParking(
              vehicleId: effect.vehicleId,
              latitude: effect.latitude,
              longitude: effect.longitude,
              accuracyM: effect.accuracyM,
              source: ParkingSource.auto,
              parkedAt: effect.parkedAt,
            );
            await NotificationService.showAutoParkedNotice(effect.vehicleName);
            service.invoke('parkingUpdated', {'vehicleId': effect.vehicleId});
          } catch (e) {
            await storage.enqueuePendingUpload(pendingUpload);
            await storage.appendDebugLog(
              'Sin conexión: aparcamiento en cola local (${effect.vehicleName}): $e',
            );
          }
        } else {
          await storage.enqueuePendingUpload(pendingUpload);
          await storage.appendDebugLog(
            'Sin conexión: aparcamiento en cola local (${effect.vehicleName}).',
          );
        }
      case TrackerAmbiguousParkEffect(:final confirmation):
        final recentByVehicle = await fetchCandidateRecentParkings(
          confirmation.candidateVehicles,
        );
        final flat = recentByVehicle.values.expand((e) => e).toList();
        if (isPendingSatisfiedByParkings(
          pending: confirmation,
          recentParkings: flat,
        )) {
          final candidateIds =
              confirmation.candidateVehicles.map((v) => v.id).toSet();
          final matchedManual = flat.any(
            (loc) =>
                candidateIds.contains(loc.vehicleId) &&
                loc.source == ParkingSource.manual &&
                loc.parkedAt.difference(confirmation.parkedAt).abs() <=
                    const Duration(minutes: 10) &&
                GeoUtils.distanceMeters(
                      confirmation.latitude,
                      confirmation.longitude,
                      loc.latitude,
                      loc.longitude,
                    ) <=
                    120.0,
          );
          await storage.appendDebugLog(
            matchedManual
                ? 'Aviso omitido: ya existe un aparcamiento manual reciente en este punto.'
                : 'Aviso omitido: un acompañante del grupo ya registró el aparcamiento.',
          );
          engine.clearResumeWindow();
          await storage.saveDetectorState(engine.toJson());
          unawaited(syncLogsToSupabase(force: true));
          break;
        }
        final remainingCandidates = filterMovedPartnerCandidates(
          pending: confirmation,
          recentByVehicle: recentByVehicle,
        );
        final addressLabel = await geocoder.reverseGeocode(
          latitude: confirmation.latitude,
          longitude: confirmation.longitude,
        );
        final enriched = confirmation.copyWith(
          candidateVehicles: remainingCandidates,
          addressLabel: addressLabel,
        );
        hasPendingConfirmationFlag = true;
        lastPendingRemoteCheckAt = DateTime.now();
        await storage.savePendingConfirmation(enriched);
        await storage.appendDebugLog(
          enriched.isSingleVehicle
              ? 'Aparcamiento detectado (${enriched.candidateVehicles.first.name}'
                    '${enriched.addressLabel != null ? ' · ${enriched.addressLabel}' : ''}): esperando confirmación.'
              : 'Varios coches en la zona (${enriched.candidateVehicles.length}'
                    '${enriched.addressLabel != null ? ' · ${enriched.addressLabel}' : ''}): preguntando al usuario.',
        );
        await NotificationService.showAmbiguousParkingPrompt(enriched);
        service.invoke('pendingConfirmation');
      case TrackerResumeTripEffect():
        hasPendingConfirmationFlag = false;
        await storage.appendDebugLog(
          'Viaje reanudado (< 15 min): se cancela el aviso pendiente.',
        );
        await storage.savePendingConfirmation(null);
        await NotificationService.cancelAmbiguousPrompt();
        service.invoke('pendingConfirmationCleared');
    }
  };

  syncStationaryWatchdog = () {
    final hasAnyBtBinding = cachedVehicles.any(
      (v) => (v.bluetoothAddress ?? '').isNotEmpty,
    );
    final needsWatchdog =
        !stopped &&
        !isPaused &&
        (engine.state == ParkingTrackerState.parkingCandidate ||
            engine.state == ParkingTrackerState.driving ||
            engine.hasActiveBluetoothTrip ||
            hasPendingConfirmationFlag ||
            hasAnyBtBinding);
    if (!needsWatchdog) {
      stationaryTimer?.cancel();
      stationaryTimer = null;
      return;
    }

    stationaryTimer ??= Timer.periodic(
      const Duration(seconds: 15),
      (_) async {
        if (stopped || isPaused) {
          stationaryTimer?.cancel();
          stationaryTimer = null;
          return;
        }

        final nowUtc = DateTime.now().toUtc();
        final hasBtBindings = cachedVehicles.any(
          (v) => (v.bluetoothAddress ?? '').isNotEmpty,
        );
        if (hasBtBindings || engine.hasActiveBluetoothTrip) {
          final btState = await storage.loadBluetoothRuntimeState();
          final fallback = lastKnownPosition == null
              ? null
              : LocationSample(
                  latitude: lastKnownPosition!.latitude,
                  longitude: lastKnownPosition!.longitude,
                  speedMps: lastKnownPosition!.speed,
                  accuracyM: lastKnownPosition!.accuracy,
                  timestamp: lastKnownPosition!.timestamp,
                );
          final wasBt = engine.hasActiveBluetoothTrip;
          final btEffect = engine.processBluetoothState(
            btState: btState,
            vehicles: cachedVehicles,
            now: nowUtc,
            fallbackLocation: fallback,
          );
          if (!wasBt && engine.hasActiveBluetoothTrip) {
            await storage.appendDebugLog(
              'Bluetooth conectado (${engine.candidateVehicles.map((v) => v.name).join(', ')}): trayecto activo.',
            );
            await syncWakeLock();
          }
          if (btEffect is! TrackerNoEffect) {
            await storage.saveDetectorState(engine.toJson());
            await handleTrackerEffect(btEffect);
            await syncWakeLock();
            unawaited(syncLogsToSupabase(force: true));
          }
        }

        final effect = engine.evaluateStationaryTimeout(
          nowUtc,
          motionHint: latestMotion,
        );
        if (effect is! TrackerNoEffect) {
          await storage.saveDetectorState(engine.toJson());
          await handleTrackerEffect(effect);
          await syncWakeLock();
          unawaited(syncLogsToSupabase(force: true));
          await ensureGpsMode(
            desiredGpsPowerMode(
              state: engine.state,
              motionHint: latestMotion,
            ),
          );
        }

        if (engine.state == ParkingTrackerState.driving ||
            engine.state == ParkingTrackerState.parkingCandidate) {
          final hbLast = lastHeartbeatAt;
          if (hbLast == null ||
              DateTime.now().difference(hbLast) >= const Duration(minutes: 5)) {
            lastHeartbeatAt = DateTime.now();
            final silentSec = lastKnownPosition != null
                ? DateTime.now()
                    .difference(lastKnownPosition!.timestamp)
                    .inSeconds
                : -1;
            await storage.appendDebugLog(
              'Heartbeat: ${engine.state.name} · última señal GPS hace ${silentSec}s · act=${latestMotion.name}',
            );
            unawaited(syncLogsToSupabase());
          }
        }

        if (hasPendingConfirmationFlag) {
          await checkActivePendingStatus();
        }
        syncStationaryWatchdog();
      },
    );
  };

  Future<void> onPosition(Position pos) async {
    if (stopped || isPaused || await storage.isPaused()) {
      return;
    }
    lastKnownPosition = pos;

    unawaited(flushQueueIfNeeded());
    unawaited(refreshVehiclesFromSupabase());

    cachedVehicles = mergeBluetoothBindings(
      await storage.loadVehicleSnapshots(),
      await storage.loadBluetoothBindings(),
    );

    if (engine.recentPromptedAt != null &&
        await storage.loadPendingConfirmation() == null) {
      engine.clearResumeWindow();
    }

    final prevState = engine.state;
    final hasBtBindings = cachedVehicles.any(
      (v) => (v.bluetoothAddress ?? '').isNotEmpty,
    );

    if (hasBtBindings || engine.hasActiveBluetoothTrip) {
      final btState = await storage.loadBluetoothRuntimeState();
      final btEffect = engine.processBluetoothState(
        btState: btState,
        vehicles: cachedVehicles,
        now: pos.timestamp.toUtc(),
        fallbackLocation: LocationSample(
          latitude: pos.latitude,
          longitude: pos.longitude,
          speedMps: pos.speed,
          accuracyM: pos.accuracy,
          timestamp: pos.timestamp,
        ),
      );
      if (btEffect is! TrackerNoEffect) {
        await storage.saveDetectorState(engine.toJson());
        await handleTrackerEffect(btEffect);
      }
    }

    final effect = engine.processSample(
      sample: LocationSample(
        latitude: pos.latitude,
        longitude: pos.longitude,
        speedMps: pos.speed,
        accuracyM: pos.accuracy,
        timestamp: pos.timestamp,
      ),
      vehicles: cachedVehicles,
      motionHint: latestMotion,
      bluetoothMonitoringActive: hasBtBindings,
    );

    await storage.saveDetectorState(engine.toJson());
    if (engine.state != prevState) {
      double? nearestM;
      for (final v in cachedVehicles) {
        if (v.lastLatitude != null && v.lastLongitude != null) {
          final d = GeoUtils.distanceMeters(
            pos.latitude,
            pos.longitude,
            v.lastLatitude!,
            v.lastLongitude!,
          );
          if (nearestM == null || d < nearestM) nearestM = d;
        }
      }
      final nearestPart =
          nearestM != null ? ' · coche a ${nearestM.round()} m' : '';
      final kmh = (pos.speed * 3.6).toStringAsFixed(0);
      await storage.appendDebugLog(
        'Estado: ${prevState.name} -> ${engine.state.name} (${pos.speed.toStringAsFixed(1)} m/s · $kmh km/h · ±${pos.accuracy.round()} m · act=${latestMotion.name}$nearestPart)',
      );
      lastHeartbeatAt = DateTime.now();
      unawaited(syncLogsToSupabase(force: true));
    }

    await syncWakeLock();
    syncStationaryWatchdog();
    await handleTrackerEffect(effect);
  }

  ensureGpsMode = (GpsPowerMode next) async {
    if (stopped || isPaused || activePowerMode == next || isSwitchingStream) {
      return;
    }
    isSwitchingStream = true;
    try {
      await positionSub?.cancel();
      positionSub = null;
      if (stopped || isPaused) return;

      activePowerMode = next;
      positionSub = Geolocator.getPositionStream(
        locationSettings: buildAndroidLocationSettings(next),
      ).listen(
        (pos) async {
          await onPosition(pos);
          if (!stopped && !isPaused) {
            await ensureGpsMode(
              desiredGpsPowerMode(
                state: engine.state,
                motionHint: latestMotion,
              ),
            );
          }
        },
        onError: (Object error) async {
          await storage.appendDebugLog('Error de GPS en segundo plano: $error');
        },
        cancelOnError: false,
      );

      await storage.appendDebugLog(
        next == GpsPowerMode.highAccuracy
            ? 'GPS: modo alta precisión (4 s / 0 m).'
            : 'GPS: modo bajo consumo (20 s / 25 m).',
      );
    } catch (e) {
      activePowerMode = null;
      await storage.appendDebugLog('No se pudo iniciar flujo GPS ($next): $e');
    } finally {
      isSwitchingStream = false;
    }

    if (!stopped && !isPaused) {
      final desired = desiredGpsPowerMode(
        state: engine.state,
        motionHint: latestMotion,
      );
      if (desired != activePowerMode) {
        unawaited(ensureGpsMode(desired));
      }
    }
  };

  service.on('stopService').listen((_) async {
    await stopAll();
  });

  service.on('confirmationResolved').listen((_) async {
    hasPendingConfirmationFlag = false;
    engine.clearResumeWindow();
    await storage.saveDetectorState(engine.toJson());
    syncStationaryWatchdog();
  });

  service.on('pauseChanged').listen((event) async {
    isPaused = (event?['paused'] as bool?) ?? false;
    if (isPaused) {
      await storage.appendDebugLog('Rastreo pausado por el usuario.');
      await stopAll();
    }
  });

  service.on('vehiclesUpdated').listen((_) async {
    cachedVehicles = mergeBluetoothBindings(
      await storage.loadVehicleSnapshots(),
      await storage.loadBluetoothBindings(),
    );
  });

  var activityPermGranted = await storage.isActivityRecognitionGranted();
  try {
    final perm = await ar.FlutterActivityRecognition.instance.checkPermission();
    activityPermLabel = perm.name;
    if (perm == ar.ActivityPermission.GRANTED) {
      activityPermGranted = true;
      await storage.setActivityRecognitionGranted(true);
    } else if (perm == ar.ActivityPermission.PERMANENTLY_DENIED ||
        perm == ar.ActivityPermission.DENIED) {
      activityPermGranted = false;
      await storage.setActivityRecognitionGranted(false);
    }
  } catch (e) {
    activityPermLabel =
        activityPermGranted ? 'granted(cached)' : 'unavailable';
    await storage.appendDebugLog(
      'ActivityRecognition checkPermission falló en segundo plano ($activityPermLabel): $e',
    );
  }

  if (activityPermGranted) {
    try {
      activitySub = ar.FlutterActivityRecognition.instance.activityStream.listen(
        (activity) {
          final nextMotion = switch (activity.type) {
            ar.ActivityType.WALKING || ar.ActivityType.RUNNING =>
              MotionHint.walking,
            ar.ActivityType.IN_VEHICLE => MotionHint.inVehicle,
            ar.ActivityType.STILL => MotionHint.still,
            ar.ActivityType.ON_BICYCLE || ar.ActivityType.UNKNOWN =>
              MotionHint.unknown,
          };
          if (nextMotion != latestMotion) {
            final prevMotion = latestMotion;
            latestMotion = nextMotion;
            unawaited(
              storage.appendDebugLog(
                'Actividad: ${prevMotion.name} -> ${nextMotion.name}',
              ),
            );
          }
          if (!stopped && !isPaused) {
            unawaited(
              ensureGpsMode(
                desiredGpsPowerMode(
                  state: engine.state,
                  motionHint: latestMotion,
                ),
              ),
            );
            if (latestMotion == MotionHint.inVehicle ||
                latestMotion == MotionHint.walking) {
              unawaited(
                refreshVehiclesFromSupabase(
                  minInterval: const Duration(seconds: 90),
                ),
              );
            }
          }
        },
        onError: (Object error) {
          unawaited(
            storage.appendDebugLog('ActivityRecognition stream error: $error'),
          );
        },
      );
    } catch (e) {
      activityPermLabel = 'stream_error';
      await storage.appendDebugLog(
        'No se pudo suscribir a ActivityRecognition en segundo plano: $e',
      );
    }
  }

  await flushQueueIfNeeded(force: true);
  await refreshVehiclesFromSupabase(force: true);

  periodicSyncTimer = Timer.periodic(const Duration(minutes: 15), (_) {
    unawaited(refreshVehiclesFromSupabase());
    unawaited(flushQueueIfNeeded());
    unawaited(syncLogsToSupabase());
  });

  final btCount =
      cachedVehicles.where((v) => (v.bluetoothAddress ?? '').isNotEmpty).length;
  await storage.appendDebugLog(
    'Motor GPS iniciado ($deviceLabel · ubic=$locationPermLabel · act=$activityPermLabel · coches=${cachedVehicles.length} · bt=$btCount).',
  );
  unawaited(syncLogsToSupabase(force: true));

  await syncWakeLock();
  syncStationaryWatchdog();

  await ensureGpsMode(
    desiredGpsPowerMode(
      state: engine.state,
      motionHint: latestMotion,
    ),
  );
}

/// Controlador del servicio de rastreo en segundo plano desde la UI.
class BackgroundTrackingService {
  BackgroundTrackingService({required this._storage});

  final TrackingStorageService _storage;
  final FlutterBackgroundService _service = FlutterBackgroundService();
  bool _configured = false;

  Stream<Map<String, dynamic>?> onEvent(String method) =>
      kIsWeb ? const Stream<Map<String, dynamic>?>.empty() : _service.on(method);

  Future<void> configure() async {
    if (kIsWeb || _configured) return;
    await NotificationService.initialize();
    await _service.configure(
      androidConfiguration: AndroidConfiguration(
        onStart: onBackgroundTrackingStart,
        autoStart: false,
        autoStartOnBoot: true,
        isForegroundMode: true,
        notificationChannelId: kTrackingChannelId,
        initialNotificationTitle: 'pinCoche',
        initialNotificationContent: 'Detección activa en segundo plano',
        foregroundServiceNotificationId: kTrackingNotificationId,
        foregroundServiceTypes: const [AndroidForegroundType.location],
      ),
      iosConfiguration: IosConfiguration(
        autoStart: false,
        onForeground: onBackgroundTrackingStart,
        onBackground: onIosBackgroundTracking,
      ),
    );
    _configured = true;
  }

  Future<bool> isRunning() async => kIsWeb ? false : _service.isRunning();

  Future<void> syncVehicles(List<VehicleSnapshot> vehicles) async {
    await _storage.saveVehicleSnapshots(vehicles);
    if (kIsWeb) return;
    if (await _service.isRunning()) {
      _service.invoke('vehiclesUpdated');
    }
  }

  Future<void> setPaused(bool paused) async {
    await _storage.setPaused(paused);
    if (kIsWeb) return;
    if (paused) {
      if (await _service.isRunning()) {
        _service.invoke('pauseChanged', {'paused': true});
        _service.invoke('stopService');
      }
    } else {
      await startIfPermitted();
    }
  }

  Future<bool> startIfPermitted() async {
    if (kIsWeb) return false;
    if (await _storage.isPaused()) return false;
    final perm = await Geolocator.checkPermission();
    if (perm != LocationPermission.always &&
        perm != LocationPermission.whileInUse) {
      return false;
    }
    await configure();
    if (!await _service.isRunning()) {
      return _service.startService();
    }
    return true;
  }

  /// Notifica al servicio en segundo plano que el aviso pendiente ya se resolvió o descartó.
  Future<void> notifyConfirmationResolved() async {
    if (kIsWeb) return;
    if (await _service.isRunning()) {
      _service.invoke('confirmationResolved');
    }
  }

  /// Detiene explícitamente el servicio en segundo plano (p. ej. al cerrar sesión).
  Future<void> stop() async {
    if (kIsWeb) return;
    if (await _service.isRunning()) {
      _service.invoke('stopService');
    }
  }
}
