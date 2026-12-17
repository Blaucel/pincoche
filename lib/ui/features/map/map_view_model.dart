import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';
import '../../../core/utils/error_formatter.dart';
import '../../../core/utils/geo_utils.dart';
import '../../../data/repositories/debug_log_repository.dart';
import '../../../data/repositories/parking_repository.dart';
import '../../../data/services/device_bridge_service.dart';
import '../../../data/services/notification_service.dart';
import '../../../data/services/reverse_geocoding_service.dart';
import '../../../data/services/tracking_storage_service.dart';
import '../../../data/services/walking_route_service.dart';
import '../../../domain/models/parking_detection.dart';
import '../../../domain/models/parking_location.dart';
import '../../../domain/models/vehicle.dart';
import '../../../domain/models/walking_route.dart';
import '../../../domain/use_cases/parking_detector_engine.dart';
import '../../../features/tracking/background_tracking_service.dart';

/// ViewModel de la pantalla principal de mapa, aparcamientos y control de privacidad.
class MapViewModel extends ChangeNotifier {
  MapViewModel({
    required this._parkingRepository,
    required this._storage,
    required this._trackingService,
    WalkingRouteService? routeService,
    ReverseGeocodingService? geocodingService,
    DeviceBridgeService? deviceBridge,
    DebugLogRepository? debugLogRepository,
    this.isDemoMode = false,
  }) : _routeService = routeService ?? WalkingRouteService(),
       _geocodingService = geocodingService ?? ReverseGeocodingService(),
       _deviceBridge = deviceBridge ?? DeviceBridgeService(),
       _debugLogRepository = debugLogRepository ?? DebugLogRepository();

  final ParkingRepository _parkingRepository;
  final TrackingStorageService _storage;
  final BackgroundTrackingService _trackingService;
  final WalkingRouteService _routeService;
  final ReverseGeocodingService _geocodingService;
  final DeviceBridgeService _deviceBridge;
  final DebugLogRepository _debugLogRepository;
  final bool isDemoMode;

  RealtimeChannel? _realtimeChannel;
  StreamSubscription<Map<String, dynamic>?>? _bgParkingSub;
  StreamSubscription<Map<String, dynamic>?>? _bgPendingSub;
  StreamSubscription<Map<String, dynamic>?>? _bgPendingClearedSub;
  StreamSubscription<String>? _notifPickedSub;
  StreamSubscription<void>? _notifDismissedSub;
  StreamSubscription<Position>? _livePositionSub;

  final ParkingDetectorEngine _foregroundDetector = ParkingDetectorEngine();

  List<Vehicle> _vehicles = const [];
  List<Vehicle> get vehicles => _vehicles;

  Vehicle? _selectedVehicle;
  Vehicle? get selectedVehicle => _selectedVehicle;

  Map<String, List<ParkingLocation>> _parkingsByVehicle = const {};
  Map<String, List<ParkingLocation>> get parkingsByVehicle =>
      _parkingsByVehicle;

  Position? _myPosition;
  Position? get myPosition => _myPosition;

  ({double latitude, double longitude})? _cachedLastUserPosition;
  ({double latitude, double longitude})? get initialUserLocation {
    final pos = _myPosition;
    if (pos != null) {
      return (latitude: pos.latitude, longitude: pos.longitude);
    }
    return _cachedLastUserPosition;
  }

  bool _isPaused = false;
  bool get isPaused => _isPaused;

  bool _showHistoryPins = true;
  bool get showHistoryPins => _showHistoryPins;

  bool _isBusy = false;
  bool get isBusy => _isBusy;

  bool _hasLocationPermission = false;
  bool get hasLocationPermission => _hasLocationPermission;

  bool _hasBackgroundPermission = false;
  bool get hasBackgroundPermission => _hasBackgroundPermission;

  bool _isIgnoringBatteryOptimizations = true;
  bool get isIgnoringBatteryOptimizations => _isIgnoringBatteryOptimizations;

  bool _isBackgroundTrackingActive = false;
  bool get isBackgroundTrackingActive => _isBackgroundTrackingActive;

  bool get usesForegroundDetector =>
      kIsWeb || isDemoMode || !_isBackgroundTrackingActive;

  @visibleForTesting
  void setBackgroundTrackingActiveForTest(bool active) {
    _isBackgroundTrackingActive = active;
  }

  Map<String, BluetoothCarBinding> _btBindings = const {};

  List<DeviceDebugLogRecord> _remoteDeviceLogs = const [];
  List<DeviceDebugLogRecord> get remoteDeviceLogs => _remoteDeviceLogs;

  bool _isSyncingRemoteLogs = false;
  bool get isSyncingRemoteLogs => _isSyncingRemoteLogs;

  bool _showGpsTester = false;
  bool get showGpsTester => _showGpsTester;

  bool _isSimulatingDrive = false;
  bool get isSimulatingDrive => _isSimulatingDrive;

  double? _currentSpeedKmh;
  double? get currentSpeedKmh => _currentSpeedKmh;

  bool get isListeningRealGps => _livePositionSub != null;
  ParkingTrackerState get detectorState => _foregroundDetector.state;

  PendingParkingConfirmation? _pendingConfirmation;
  PendingParkingConfirmation? get pendingConfirmation => _pendingConfirmation;

  List<String> _debugLogs = const [];
  List<String> get debugLogs => _debugLogs;

  String? _statusMessage;
  String? get statusMessage => _statusMessage;

  ({double lat, double lon})? _pendingCameraTarget;
  ({double minLat, double minLon, double maxLat, double maxLon})?
      _pendingCameraBounds;

  WalkingRoute? _activeRoute;
  WalkingRoute? get activeRoute => _activeRoute;

  bool _isCalculatingRoute = false;
  bool get isCalculatingRoute => _isCalculatingRoute;

  DateTime? _lastRouteRefreshAt;

  String? consumeStatusMessage() {
    final msg = _statusMessage;
    _statusMessage = null;
    return msg;
  }

  ({double lat, double lon})? consumePendingCameraTarget() {
    final target = _pendingCameraTarget;
    _pendingCameraTarget = null;
    return target;
  }

  ({double minLat, double minLon, double maxLat, double maxLon})?
      consumePendingCameraBounds() {
    final bounds = _pendingCameraBounds;
    _pendingCameraBounds = null;
    return bounds;
  }

  List<ParkingLocation> get selectedHistory {
    final v = _selectedVehicle;
    if (v == null) return const [];
    return _parkingsByVehicle[v.id] ?? const [];
  }

  ParkingLocation? get selectedLatestParking {
    final hist = selectedHistory;
    return hist.isEmpty ? null : hist.first;
  }

  double? get distanceToSelectedVehicleMeters {
    final pos = _myPosition;
    final latest = selectedLatestParking;
    if (pos == null || latest == null) return null;
    return GeoUtils.distanceMeters(
      pos.latitude,
      pos.longitude,
      latest.latitude,
      latest.longitude,
    );
  }

  Future<void> initialize(List<Vehicle> vehicles) async {
    _vehicles = vehicles;
    _isPaused = await _storage.isPaused();
    _pendingConfirmation = await _storage.loadPendingConfirmation();
    _debugLogs = await _storage.loadDebugLogs();
    _cachedLastUserPosition = await _storage.loadLastUserPosition();
    _btBindings = await _storage.loadBluetoothBindings();

    final savedSelectedId = await _storage.getSelectedVehicleId();
    if (vehicles.isNotEmpty) {
      _selectedVehicle = vehicles.firstWhere(
        (v) => v.id == savedSelectedId,
        orElse: () => vehicles.first,
      );
    } else {
      _selectedVehicle = null;
    }

    await refreshPermissionState();
    await refreshParkings();

    _realtimeChannel ??= _parkingRepository.subscribeToParkingUpdates(
      onChanged: () => refreshParkings(),
    );

    _bgParkingSub ??= _trackingService.onEvent('parkingUpdated').listen((_) {
      refreshParkings();
    });
    _bgPendingSub ??=
        _trackingService.onEvent('pendingConfirmation').listen((_) async {
      _pendingConfirmation = await _storage.loadPendingConfirmation();
      _debugLogs = await _storage.loadDebugLogs();
      notifyListeners();
    });
    _bgPendingClearedSub ??= _trackingService
        .onEvent('pendingConfirmationCleared')
        .listen((_) async {
      _pendingConfirmation = null;
      _debugLogs = await _storage.loadDebugLogs();
      notifyListeners();
    });
    _notifPickedSub ??= NotificationService.onVehiclePicked.listen((vehicleId) async {
      if (isDemoMode && _pendingConfirmation != null) {
        await resolvePendingConfirmation(vehicleId);
        return;
      }
      _pendingConfirmation = await _storage.loadPendingConfirmation();
      await refreshParkings();
    });
    _notifDismissedSub ??= NotificationService.onParkingDismissed.listen((_) async {
      _pendingConfirmation = null;
      _debugLogs = await _storage.loadDebugLogs();
      notifyListeners();
    });

    if (!_isPaused && _hasLocationPermission) {
      final started = await _trackingService.startIfPermitted();
      _isBackgroundTrackingActive =
          started || await _trackingService.isRunning();
    } else {
      _isBackgroundTrackingActive = false;
    }
    notifyListeners();
  }

  Future<void> updateVehicles(List<Vehicle> vehicles) async {
    _vehicles = vehicles;
    if (vehicles.isEmpty) {
      _selectedVehicle = null;
      _activeRoute = null;
    } else {
      final currentId = _selectedVehicle?.id;
      _selectedVehicle = vehicles.firstWhere(
        (v) => v.id == currentId,
        orElse: () => vehicles.first,
      );
      if (_activeRoute != null &&
          !vehicles.any((v) => v.id == _activeRoute!.vehicleId)) {
        _activeRoute = null;
      }
    }
    await refreshParkings();
  }

  Future<void> selectVehicle(Vehicle vehicle, {bool focusOnMap = true}) async {
    _selectedVehicle = vehicle;
    if (_activeRoute != null && _activeRoute!.vehicleId != vehicle.id) {
      _activeRoute = null;
    }
    if (focusOnMap) {
      final history = _parkingsByVehicle[vehicle.id] ?? const [];
      if (history.isNotEmpty) {
        _pendingCameraTarget = (
          lat: history.first.latitude,
          lon: history.first.longitude,
        );
      } else {
        _statusMessage = '${vehicle.name} aún no tiene aparcamiento registrado.';
      }
    }
    notifyListeners();
    try {
      await _storage.setSelectedVehicleId(vehicle.id);
    } catch (_) {}
  }

  void toggleShowHistoryPins() {
    _showHistoryPins = !_showHistoryPins;
    notifyListeners();
  }

  void toggleGpsTester() {
    _showGpsTester = !_showGpsTester;
    notifyListeners();
  }

  List<VehicleSnapshot> _buildVehicleSnapshots() {
    final base = _vehicles.map((v) {
      final list = _parkingsByVehicle[v.id] ?? const [];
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
    return mergeBluetoothBindings(base, _btBindings);
  }

  Future<void> enableLiveGpsTesting() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      _hasLocationPermission = perm == LocationPermission.whileInUse ||
          perm == LocationPermission.always;
      _hasBackgroundPermission = perm == LocationPermission.always;

      if (!_hasLocationPermission) {
        _statusMessage = 'Permiso de ubicación denegado.';
        notifyListeners();
        return;
      }

      await _livePositionSub?.cancel();
      _foregroundDetector.reset();

      _livePositionSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 3,
        ),
      ).listen(
        (pos) async {
          await _handleForegroundPosition(pos);
        },
        onError: (Object error) async {
          await _storage.appendDebugLog('GPS en vivo error: $error');
          _statusMessage = ErrorFormatter.friendlyMessage(
            error,
            fallback: 'Error leyendo la señal GPS.',
          );
          notifyListeners();
        },
      );

      final current = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 8),
        ),
      );
      await _handleForegroundPosition(current);
      _statusMessage = 'GPS en vivo activado.';
    } catch (e) {
      _statusMessage = ErrorFormatter.friendlyMessage(
        e,
        fallback: 'No se pudo activar el GPS.',
      );
    }
    notifyListeners();
  }

  Future<void> stopLiveGpsTesting() async {
    await _livePositionSub?.cancel();
    _livePositionSub = null;
    _currentSpeedKmh = null;
    _foregroundDetector.reset();
    notifyListeners();
  }

  Future<void> _handleForegroundPosition(Position pos) async {
    _myPosition = pos;
    _cachedLastUserPosition = (
      latitude: pos.latitude,
      longitude: pos.longitude,
    );
    unawaited(_storage.saveLastUserPosition(pos.latitude, pos.longitude));
    _currentSpeedKmh = pos.speed >= 0 ? pos.speed * 3.6 : 0.0;
    if (_isPaused || !usesForegroundDetector) {
      await _refreshActiveRouteOnMove(pos);
      notifyListeners();
      return;
    }

    final prevState = _foregroundDetector.state;
    final effect = _foregroundDetector.processSample(
      sample: LocationSample(
        latitude: pos.latitude,
        longitude: pos.longitude,
        speedMps: pos.speed,
        accuracyM: pos.accuracy,
        timestamp: pos.timestamp,
      ),
      vehicles: _buildVehicleSnapshots(),
    );
    if (_foregroundDetector.state != prevState) {
      await _storage.appendDebugLog(
        'GPS vivo: ${prevState.name} -> ${_foregroundDetector.state.name}',
      );
      _debugLogs = await _storage.loadDebugLogs();
    }
    await _applyDetectorEffect(effect);
    await _refreshActiveRouteOnMove(pos);
    notifyListeners();
  }

  Future<void> _refreshActiveRouteOnMove(Position pos) async {
    final route = _activeRoute;
    if (route == null || _isCalculatingRoute) return;

    final distToDest = GeoUtils.distanceMeters(
      pos.latitude,
      pos.longitude,
      route.destination.latitude,
      route.destination.longitude,
    );
    if (distToDest <= 20) {
      final vehicleName = route.vehicleName;
      _activeRoute = null;
      _statusMessage = '¡Has llegado a $vehicleName!';
      return;
    }

    final movedFromOrigin = GeoUtils.distanceMeters(
      pos.latitude,
      pos.longitude,
      route.origin.latitude,
      route.origin.longitude,
    );
    final lastRefresh = _lastRouteRefreshAt;
    final canRefreshTime = lastRefresh == null ||
        DateTime.now().difference(lastRefresh) >= const Duration(seconds: 10);
    if (movedFromOrigin <= 35 || !canRefreshTime) return;

    try {
      final updated = await _routeService.fetchWalkingRoute(
        vehicleId: route.vehicleId,
        vehicleName: route.vehicleName,
        origin: RoutePoint(latitude: pos.latitude, longitude: pos.longitude),
        destination: route.destination,
      );
      if (_activeRoute?.vehicleId == route.vehicleId) {
        _activeRoute = updated;
        _lastRouteRefreshAt = DateTime.now();
      }
    } catch (_) {}
  }

  Future<void> _applyDetectorEffect(TrackerEffect effect) async {
    switch (effect) {
      case TrackerNoEffect():
        break;
      case TrackerAutoParkedEffect():
        try {
          await _parkingRepository.recordParking(
            vehicleId: effect.vehicleId,
            latitude: effect.latitude,
            longitude: effect.longitude,
            accuracyM: effect.accuracyM,
            source: ParkingSource.auto,
            parkedAt: effect.parkedAt,
          );
          await _storage.appendDebugLog(
            'Aparcamiento automático confirmado: ${effect.vehicleName}',
          );
          await NotificationService.showAutoParkedNotice(effect.vehicleName);
          _pendingCameraTarget = (lat: effect.latitude, lon: effect.longitude);
          await refreshParkings();
          _statusMessage = 'Aparcamiento detectado: ${effect.vehicleName}.';
        } catch (_) {
          if (!isDemoMode) {
            await _storage.enqueuePendingUpload(
              PendingParkingUpload(
                id: '${effect.vehicleId}_${effect.parkedAt.toUtc().millisecondsSinceEpoch}',
                vehicleId: effect.vehicleId,
                vehicleName: effect.vehicleName,
                latitude: effect.latitude,
                longitude: effect.longitude,
                accuracyM: effect.accuracyM,
                source: ParkingSource.auto.value,
                parkedAt: effect.parkedAt,
              ),
            );
            await _storage.appendDebugLog(
              'Sin conexión: aparcamiento en cola local (${effect.vehicleName}).',
            );
            _debugLogs = await _storage.loadDebugLogs();
            _statusMessage =
                'Sin conexión: aparcamiento de ${effect.vehicleName} guardado en cola local.';
          }
        }
      case TrackerAmbiguousParkEffect(:final confirmation):
        final flatParkings =
            _parkingsByVehicle.values.expand((e) => e).toList();
        if (isPendingSatisfiedByParkings(
          pending: confirmation,
          recentParkings: flatParkings,
        )) {
          _foregroundDetector.clearResumeWindow();
          await _storage.appendDebugLog(
            'Aviso omitido en primer plano: un familiar ya registró el aparcamiento.',
          );
          _debugLogs = await _storage.loadDebugLogs();
          break;
        }
        final addressLabel = await _geocodingService.reverseGeocode(
          latitude: confirmation.latitude,
          longitude: confirmation.longitude,
        );
        final filteredCandidates = filterMovedPartnerCandidates(
          pending: confirmation,
          recentByVehicle: _parkingsByVehicle,
        );
        final enriched = confirmation.copyWith(
          candidateVehicles: filteredCandidates,
          addressLabel: addressLabel,
        );
        await _storage.savePendingConfirmation(enriched);
        await _storage.appendDebugLog(
          'Varios coches en zona (${enriched.candidateVehicles.length}): pregunta lanzada.',
        );
        _pendingConfirmation = enriched;
        _debugLogs = await _storage.loadDebugLogs();
        await NotificationService.showAmbiguousParkingPrompt(enriched);
      case TrackerResumeTripEffect():
        _pendingConfirmation = null;
        await _storage.savePendingConfirmation(null);
        await NotificationService.cancelAmbiguousPrompt();
        await _storage.appendDebugLog(
          'Viaje reanudado (< 15 min): aviso provisional cancelado.',
        );
        _debugLogs = await _storage.loadDebugLogs();
    }
  }

  Future<void> runSimulatedDriveDemo() async {
    if ((!kDebugMode && !isDemoMode) || _isSimulatingDrive || _vehicles.isEmpty) {
      return;
    }
    final selected = _selectedVehicle ?? _vehicles.first;
    final latest = (_parkingsByVehicle[selected.id] ?? const []).firstOrNull;
    final baseLat = latest?.latitude ?? 40.41920;
    final baseLon = latest?.longitude ?? -3.68870;

    _isSimulatingDrive = true;
    _foregroundDetector.reset();
    notifyListeners();

    final t0 = DateTime.now();
    final steps = <({double dLat, double dLon, double speedMps, int sec, MotionHint motion})>[
      (dLat: 0.00005, dLon: 0.00002, speedMps: 1.0, sec: 0, motion: MotionHint.walking),
      (dLat: 0.00025, dLon: 0.00010, speedMps: 8.5, sec: 10, motion: MotionHint.inVehicle),
      (dLat: 0.00140, dLon: 0.00080, speedMps: 11.5, sec: 28, motion: MotionHint.inVehicle),
      (dLat: 0.00310, dLon: 0.00210, speedMps: 9.2, sec: 65, motion: MotionHint.inVehicle),
      (dLat: 0.00330, dLon: 0.00230, speedMps: 0.4, sec: 80, motion: MotionHint.still),
      (dLat: 0.00340, dLon: 0.00235, speedMps: 0.8, sec: 185, motion: MotionHint.walking),
    ];

    try {
      final selectedSnapshot = VehicleSnapshot(
        id: selected.id,
        name: selected.name,
        colorHex: selected.colorHex,
        iconKey: selected.iconKey,
        lastLatitude: baseLat,
        lastLongitude: baseLon,
      );
      for (final s in steps) {
        if (!_isSimulatingDrive) break;
        final sampleLat = baseLat + s.dLat;
        final sampleLon = baseLon + s.dLon;
        final sampleTs = t0.add(Duration(seconds: s.sec));
        final sample = LocationSample(
          latitude: sampleLat,
          longitude: sampleLon,
          speedMps: s.speedMps,
          accuracyM: 6.0,
          timestamp: sampleTs,
        );
        _myPosition = Position(
          longitude: sampleLon,
          latitude: sampleLat,
          timestamp: sampleTs,
          accuracy: 6.0,
          altitude: 0.0,
          altitudeAccuracy: 0.0,
          heading: 35.0,
          headingAccuracy: 5.0,
          speed: s.speedMps,
          speedAccuracy: 0.5,
          isMocked: true,
        );
        _pendingCameraTarget = (lat: sampleLat, lon: sampleLon);
        _currentSpeedKmh = s.speedMps * 3.6;
        final prev = _foregroundDetector.state;
        final effect = _foregroundDetector.processSample(
          sample: sample,
          vehicles: [selectedSnapshot],
          motionHint: s.motion,
        );
        if (_foregroundDetector.state != prev) {
          await _storage.appendDebugLog(
            'Simulación: ${prev.name} -> ${_foregroundDetector.state.name} (${_currentSpeedKmh!.toStringAsFixed(0)} km/h)',
          );
          _debugLogs = await _storage.loadDebugLogs();
        }
        await _applyDetectorEffect(effect);
        notifyListeners();
        await Future<void>.delayed(const Duration(milliseconds: 900));
      }
    } finally {
      _isSimulatingDrive = false;
      _currentSpeedKmh = _livePositionSub != null ? _currentSpeedKmh : null;
      notifyListeners();
    }
  }

  Future<void> requestDisableBatteryOptimization() async {
    await _deviceBridge.requestIgnoreBatteryOptimizations();
    _isIgnoringBatteryOptimizations =
        await _deviceBridge.isIgnoringBatteryOptimizations();
    notifyListeners();
  }

  Future<void> onAppResumed() async {
    await refreshPermissionState();
    if (!_isPaused && _hasLocationPermission) {
      final started = await _trackingService.startIfPermitted();
      _isBackgroundTrackingActive =
          started || await _trackingService.isRunning();
    } else {
      _isBackgroundTrackingActive = false;
    }
    await refreshParkings();
  }

  Future<void> refreshPermissionState() async {
    final perm = await Geolocator.checkPermission();
    _hasLocationPermission = perm == LocationPermission.whileInUse ||
        perm == LocationPermission.always;
    _hasBackgroundPermission = perm == LocationPermission.always;
    _isIgnoringBatteryOptimizations =
        await _deviceBridge.isIgnoringBatteryOptimizations();
    if (!kIsWeb && !isDemoMode && !_isPaused && _hasLocationPermission) {
      _isBackgroundTrackingActive = await _trackingService.isRunning();
    } else {
      _isBackgroundTrackingActive = false;
    }

    if (_hasLocationPermission && !_isPaused) {
      final hadPosition = _myPosition != null;
      if (!kIsWeb && _myPosition == null) {
        try {
          final lastKnown = await Geolocator.getLastKnownPosition();
          if (lastKnown != null) {
            _myPosition = lastKnown;
            _cachedLastUserPosition = (
              latitude: lastKnown.latitude,
              longitude: lastKnown.longitude,
            );
            _pendingCameraTarget ??= (
              lat: lastKnown.latitude,
              lon: lastKnown.longitude,
            );
            notifyListeners();
          }
        } catch (_) {}
      }
      try {
        final current = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 8),
          ),
        );
        _myPosition = current;
        _cachedLastUserPosition = (
          latitude: current.latitude,
          longitude: current.longitude,
        );
        unawaited(
          _storage.saveLastUserPosition(current.latitude, current.longitude),
        );
        if (!hadPosition) {
          _pendingCameraTarget ??= (
            lat: current.latitude,
            lon: current.longitude,
          );
        }
      } catch (_) {}

      if (!isDemoMode && _livePositionSub == null) {
        try {
          _livePositionSub = Geolocator.getPositionStream(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 3,
            ),
          ).listen(
            (pos) async {
              await _handleForegroundPosition(pos);
            },
            onError: (_) {},
            cancelOnError: false,
          );
        } catch (_) {}
      }
    }
    notifyListeners();
  }

  Future<void> refreshParkings() async {
    final ids = _vehicles.map((v) => v.id).toList();
    try {
      if (!isDemoMode) {
        final uploaded = await flushPendingParkingUploads(
          storage: _storage,
          uploader: (item) => _parkingRepository.recordParking(
            vehicleId: item.vehicleId,
            latitude: item.latitude,
            longitude: item.longitude,
            accuracyM: item.accuracyM,
            source: ParkingSource.fromString(item.source),
            parkedAt: item.parkedAt,
          ),
        );
        if (uploaded.isNotEmpty) {
          await _storage.appendDebugLog(
            'Cola offline sincronizada al abrir la app (${uploaded.length}).',
          );
        }
      }
      _btBindings = await _storage.loadBluetoothBindings();
      _parkingsByVehicle = await _parkingRepository.fetchRecentParkings(ids);
      await _trackingService.syncVehicles(_buildVehicleSnapshots());
      _pendingConfirmation = await _storage.loadPendingConfirmation();

      final pending = _pendingConfirmation;
      if (pending != null) {
        final flatParkings =
            _parkingsByVehicle.values.expand((e) => e).toList();
        final allUpdatedLater =
            pending.candidateVehicles.isNotEmpty &&
            pending.candidateVehicles.every((cand) {
              final latest =
                  (_parkingsByVehicle[cand.id] ?? const []).firstOrNull;
              return latest != null &&
                  latest.parkedAt.isAfter(
                    pending.parkedAt.add(const Duration(minutes: 1)),
                  );
            });
        if (pending.isExpired() ||
            allUpdatedLater ||
            isPendingSatisfiedByParkings(
              pending: pending,
              recentParkings: flatParkings,
            )) {
          _pendingConfirmation = null;
          _foregroundDetector.clearResumeWindow();
          await _storage.savePendingConfirmation(null);
          await NotificationService.cancelAmbiguousPrompt();
          await _trackingService.notifyConfirmationResolved();
          await _storage.appendDebugLog(
            allUpdatedLater
                ? 'Confirmación cerrada: los vehículos candidatos ya tienen un registro posterior.'
                : 'Confirmación cerrada automáticamente: un familiar ya guardó el aparcamiento.',
          );
        }
      }

      _debugLogs = await _storage.loadDebugLogs();
      notifyListeners();
    } catch (e) {
      _statusMessage = ErrorFormatter.friendlyMessage(
        e,
        fallback: 'Error actualizando aparcamientos.',
      );
      notifyListeners();
    }
  }

  Future<bool> _recordOrQueueManualParking({
    required Vehicle vehicle,
    required double latitude,
    required double longitude,
    double? accuracyM,
    required String logMessage,
    required String successMessage,
  }) async {
    final parkedAt = DateTime.now().toUtc();
    try {
      await _parkingRepository.recordParking(
        vehicleId: vehicle.id,
        latitude: latitude,
        longitude: longitude,
        accuracyM: accuracyM,
        source: ParkingSource.manual,
        parkedAt: parkedAt,
      );
      await _storage.appendDebugLog(logMessage);
      _pendingCameraTarget = (lat: latitude, lon: longitude);
      await refreshParkings();
      _statusMessage = successMessage;
      return true;
    } catch (e) {
      if (isDemoMode ||
          (e is PostgrestException &&
              (e.code == '42501' || e.code == 'P0001'))) {
        rethrow;
      }
      final offlineId =
          'manual_${vehicle.id}_${parkedAt.millisecondsSinceEpoch}';
      await _storage.enqueuePendingUpload(
        PendingParkingUpload(
          id: offlineId,
          vehicleId: vehicle.id,
          vehicleName: vehicle.name,
          latitude: latitude,
          longitude: longitude,
          accuracyM: accuracyM,
          source: ParkingSource.manual.value,
          parkedAt: parkedAt,
        ),
      );
      final optimistic = ParkingLocation(
        id: offlineId,
        vehicleId: vehicle.id,
        latitude: latitude,
        longitude: longitude,
        accuracyM: accuracyM,
        source: ParkingSource.manual,
        parkedAt: parkedAt,
      );
      final nextMap = Map<String, List<ParkingLocation>>.from(
        _parkingsByVehicle,
      );
      nextMap[vehicle.id] = [
        optimistic,
        ...(nextMap[vehicle.id] ?? const []).take(4),
      ];
      _parkingsByVehicle = nextMap;
      await _trackingService.syncVehicles(_buildVehicleSnapshots());
      await _storage.appendDebugLog(
        'Sin cobertura: aparcamiento manual en cola offline (${vehicle.name}).',
      );
      _debugLogs = await _storage.loadDebugLogs();
      _pendingCameraTarget = (lat: latitude, lon: longitude);
      _statusMessage =
          'Sin cobertura: ubicación de ${vehicle.name} guardada en cola offline.';
      return true;
    }
  }

  Future<bool> parkSelectedVehicleHere() async {
    final vehicle = _selectedVehicle;
    if (vehicle == null) return false;

    _isBusy = true;
    _statusMessage = null;
    notifyListeners();

    try {
      double lat;
      double lon;
      double accuracy;
      var usedRealGps = true;
      try {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.best,
            timeLimit: Duration(seconds: 6),
          ),
        );
        _myPosition = pos;
        lat = pos.latitude;
        lon = pos.longitude;
        accuracy = pos.accuracy;
      } catch (_) {
        if (!isDemoMode) rethrow;
        usedRealGps = false;
        final jitter = (DateTime.now().millisecond % 9 - 4) * 0.00025;
        lat = 40.4202 + jitter;
        lon = -3.6880 + jitter;
        accuracy = 6.0;
      }

      return await _recordOrQueueManualParking(
        vehicle: vehicle,
        latitude: lat,
        longitude: lon,
        accuracyM: accuracy,
        logMessage:
            'Aparcamiento manual (${usedRealGps ? 'GPS real' : 'demo'}) para ${vehicle.name}',
        successMessage: usedRealGps
            ? 'Aparcamiento guardado con GPS actual para ${vehicle.name}.'
            : 'Aparcamiento guardado (coordenada demo) para ${vehicle.name}.',
      );
    } catch (e) {
      _statusMessage = ErrorFormatter.friendlyMessage(
        e,
        fallback: 'No se pudo obtener tu ubicación GPS actual.',
      );
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<String?> lookupAddressLabel(double latitude, double longitude) {
    return _geocodingService.reverseGeocode(
      latitude: latitude,
      longitude: longitude,
    );
  }

  /// Guarda manualmente el vehículo seleccionado en un punto elegido en el mapa.
  Future<bool> parkSelectedVehicleAt({
    required double latitude,
    required double longitude,
    String? addressLabel,
  }) async {
    final vehicle = _selectedVehicle;
    if (vehicle == null) return false;

    _isBusy = true;
    _statusMessage = null;
    notifyListeners();

    try {
      final resolvedAddress =
          (addressLabel != null && addressLabel.trim().isNotEmpty)
          ? addressLabel.trim()
          : await _geocodingService.reverseGeocode(
              latitude: latitude,
              longitude: longitude,
            );
      return await _recordOrQueueManualParking(
        vehicle: vehicle,
        latitude: latitude,
        longitude: longitude,
        logMessage:
            'Aparcamiento fijado en el mapa para ${vehicle.name}'
            '${resolvedAddress != null ? ' ($resolvedAddress)' : ''}.',
        successMessage: resolvedAddress != null
            ? 'Ubicación guardada para ${vehicle.name} ($resolvedAddress).'
            : 'Ubicación guardada en el mapa para ${vehicle.name}.',
      );
    } catch (e) {
      _statusMessage = ErrorFormatter.friendlyMessage(
        e,
        fallback: 'No se pudo guardar la ubicación en el mapa.',
      );
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<void> triggerDemoMultiVehiclePrompt() async {
    if (_vehicles.isEmpty) return;
    final candidates = _vehicles.take(3).map((v) {
      final latest = (_parkingsByVehicle[v.id] ?? const []).firstOrNull;
      return VehicleSnapshot(
        id: v.id,
        name: v.name,
        colorHex: v.colorHex,
        iconKey: v.iconKey,
        lastLatitude: latest?.latitude,
        lastLongitude: latest?.longitude,
      );
    }).toList();

    final confirmation = PendingParkingConfirmation(
      id: 'demo_${DateTime.now().millisecondsSinceEpoch}',
      latitude: 40.42250,
      longitude: -3.68600,
      accuracyM: 6.0,
      parkedAt: DateTime.now(),
      candidateVehicles: candidates,
    );
    await _storage.savePendingConfirmation(confirmation);
    await _storage.appendDebugLog(
      'Demo: varios coches en la misma zona (${candidates.length}), esperando selección.',
    );
    _pendingConfirmation = confirmation;
    _debugLogs = await _storage.loadDebugLogs();
    await NotificationService.showAmbiguousParkingPrompt(confirmation);
    notifyListeners();
  }

  Future<void> resolvePendingConfirmation(String vehicleId) async {
    final pending = _pendingConfirmation;
    if (pending == null) return;

    _isBusy = true;
    notifyListeners();
    try {
      await _parkingRepository.recordParking(
        vehicleId: vehicleId,
        latitude: pending.latitude,
        longitude: pending.longitude,
        accuracyM: pending.accuracyM,
        source: ParkingSource.auto,
        parkedAt: pending.parkedAt,
      );
      _foregroundDetector.clearResumeWindow();
      await _storage.savePendingConfirmation(null);
      await NotificationService.cancelAmbiguousPrompt();
      await _trackingService.notifyConfirmationResolved();
      _pendingConfirmation = null;
      _pendingCameraTarget = (lat: pending.latitude, lon: pending.longitude);
      await refreshParkings();
      _statusMessage = 'Aparcamiento asignado correctamente.';
    } catch (e) {
      _statusMessage = ErrorFormatter.friendlyMessage(
        e,
        fallback: 'No se pudo asignar el vehículo.',
      );
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<void> dismissPendingConfirmation() async {
    _foregroundDetector.clearResumeWindow();
    await _storage.savePendingConfirmation(null);
    await _storage.appendDebugLog(
      'Descartado: no se ha cogido ningún vehículo.',
    );
    await NotificationService.cancelAmbiguousPrompt();
    await _trackingService.notifyConfirmationResolved();
    _pendingConfirmation = null;
    _debugLogs = await _storage.loadDebugLogs();
    _statusMessage =
        'Descartado: no se ha modificado la ubicación de ningún vehículo.';
    notifyListeners();
  }

  Future<void> togglePrivacyPause() async {
    _isPaused = !_isPaused;
    await _trackingService.setPaused(_isPaused);
    _statusMessage = _isPaused
        ? 'De viaje (pausado): rastreo automático detenido.'
        : 'Rastreo automático reactivado.';
    _debugLogs = await _storage.loadDebugLogs();
    notifyListeners();
  }

  Future<void> startWalkingRouteToSelectedVehicle() async {
    final vehicle = _selectedVehicle;
    final latest = selectedLatestParking;
    if (vehicle == null || latest == null || _isCalculatingRoute) return;

    _isCalculatingRoute = true;
    _statusMessage = null;
    notifyListeners();

    try {
      var originPos = _myPosition;
      var usedDemoOrigin = false;

      if (originPos == null) {
        try {
          var perm = await Geolocator.checkPermission();
          if (perm == LocationPermission.denied) {
            perm = await Geolocator.requestPermission();
          }
          _hasLocationPermission = perm == LocationPermission.whileInUse ||
              perm == LocationPermission.always;
          _hasBackgroundPermission = perm == LocationPermission.always;
          if (_hasLocationPermission) {
            originPos = await Geolocator.getCurrentPosition(
              locationSettings: const LocationSettings(
                accuracy: LocationAccuracy.high,
                timeLimit: Duration(seconds: 6),
              ),
            );
            _myPosition = originPos;
          }
        } catch (_) {}
      }

      if (originPos == null) {
        if (!isDemoMode) {
          _statusMessage =
              'Activa el permiso de ubicación para calcular la ruta hasta tu coche.';
          return;
        }
        usedDemoOrigin = true;
        originPos = Position(
          longitude: latest.longitude - 0.0031,
          latitude: latest.latitude + 0.0022,
          timestamp: DateTime.now(),
          accuracy: 8.0,
          altitude: 0.0,
          altitudeAccuracy: 0.0,
          heading: 0.0,
          headingAccuracy: 0.0,
          speed: 0.0,
          speedAccuracy: 0.0,
          isMocked: true,
        );
        _myPosition = originPos;
      }

      final route = await _routeService.fetchWalkingRoute(
        vehicleId: vehicle.id,
        vehicleName: vehicle.name,
        origin: RoutePoint(
          latitude: originPos.latitude,
          longitude: originPos.longitude,
        ),
        destination: RoutePoint(
          latitude: latest.latitude,
          longitude: latest.longitude,
        ),
      );
      _activeRoute = route;
      _lastRouteRefreshAt = DateTime.now();
      _pendingCameraBounds = route.bounds;
      if (route.isFallbackStraightLine) {
        _statusMessage =
            'Sin conexión con el servidor de rutas: mostrando línea directa.';
      } else if (usedDemoOrigin) {
        _statusMessage =
            'Ruta a pie calculada desde ubicación demo (activa GPS para tu posición real).';
      }
    } catch (e) {
      _statusMessage = ErrorFormatter.friendlyMessage(
        e,
        fallback: 'No se pudo calcular la ruta a pie.',
      );
    } finally {
      _isCalculatingRoute = false;
      notifyListeners();
    }
  }

  void clearActiveRoute() {
    if (_activeRoute == null) return;
    _activeRoute = null;
    notifyListeners();
  }

  void focusActiveRoute() {
    final route = _activeRoute;
    if (route == null) return;
    _pendingCameraBounds = route.bounds;
    notifyListeners();
  }

  Future<void> openAppBackgroundSettings() async {
    await _deviceBridge.openAppDetailsSettings();
  }

  Future<void> syncAndLoadRemoteLogs({
    String appVersion = AppConfig.defaultVersion,
  }) async {
    if (isDemoMode || _isSyncingRemoteLogs) return;
    _isSyncingRemoteLogs = true;
    notifyListeners();
    try {
      _debugLogs = await _storage.loadDebugLogs();
      if (_debugLogs.isNotEmpty) {
        final label = await _deviceBridge.getDeviceLabel();
        await _debugLogRepository.upsertDeviceLogs(
          deviceLabel: label,
          appVersion: appVersion,
          lines: _debugLogs,
        );
      }
      _remoteDeviceLogs = await _debugLogRepository.fetchMyDeviceLogs();
    } catch (_) {
    } finally {
      _isSyncingRemoteLogs = false;
      notifyListeners();
    }
  }

  Future<void> clearLogs() async {
    await _storage.clearDebugLogs();
    _debugLogs = const [];
    if (!isDemoMode) {
      try {
        final label = await _deviceBridge.getDeviceLabel();
        await _debugLogRepository.deleteMyDeviceLogs(label);
        _remoteDeviceLogs = await _debugLogRepository.fetchMyDeviceLogs();
      } catch (_) {}
    }
    notifyListeners();
  }

  /// Limpia todo el estado en memoria, detiene el servicio GPS y borra los datos locales al cerrar sesión.
  Future<void> clearSession() async {
    await _livePositionSub?.cancel();
    _livePositionSub = null;
    await _bgParkingSub?.cancel();
    _bgParkingSub = null;
    await _bgPendingSub?.cancel();
    _bgPendingSub = null;
    await _bgPendingClearedSub?.cancel();
    _bgPendingClearedSub = null;
    await _notifPickedSub?.cancel();
    _notifPickedSub = null;
    await _notifDismissedSub?.cancel();
    _notifDismissedSub = null;

    final channel = _realtimeChannel;
    _realtimeChannel = null;
    if (channel != null) {
      try {
        await _parkingRepository.unsubscribe(channel);
      } catch (_) {}
    }

    _foregroundDetector.reset();
    _vehicles = const [];
    _selectedVehicle = null;
    _parkingsByVehicle = const {};
    _btBindings = const {};
    _remoteDeviceLogs = const [];
    _isSyncingRemoteLogs = false;
    _myPosition = null;
    _cachedLastUserPosition = null;
    _activeRoute = null;
    _pendingConfirmation = null;
    _debugLogs = const [];
    _statusMessage = null;
    _pendingCameraTarget = null;
    _pendingCameraBounds = null;
    _isPaused = false;
    _isBackgroundTrackingActive = false;
    _isIgnoringBatteryOptimizations = true;
    _currentSpeedKmh = null;
    _isSimulatingDrive = false;
    _isCalculatingRoute = false;
    _showGpsTester = false;
    _isBusy = false;

    try {
      await _trackingService.stop();
    } catch (_) {}
    await _storage.clearUserData();
    notifyListeners();
  }

  @override
  void dispose() {
    unawaited(_livePositionSub?.cancel());
    unawaited(_bgParkingSub?.cancel());
    unawaited(_bgPendingSub?.cancel());
    unawaited(_bgPendingClearedSub?.cancel());
    unawaited(_notifPickedSub?.cancel());
    unawaited(_notifDismissedSub?.cancel());
    _geocodingService.dispose();
    if (_realtimeChannel != null) {
      unawaited(_parkingRepository.unsubscribe(_realtimeChannel!));
    }
    super.dispose();
  }
}
