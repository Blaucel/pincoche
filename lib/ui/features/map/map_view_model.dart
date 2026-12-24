import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_activity_recognition/flutter_activity_recognition.dart' as ar;
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';
import '../../../core/utils/error_formatter.dart';
import '../../../core/utils/geo_utils.dart';
import '../../../data/repositories/debug_log_repository.dart';
import '../../../data/repositories/parking_repository.dart';
import '../../../data/services/device_bridge_service.dart';
import '../../../data/services/notification_service.dart';
import '../../../data/services/reverse_geocoding_service.dart';
import '../../../data/services/supabase_service.dart';
import '../../../data/services/tracking_storage_service.dart';
import '../../../data/services/walking_route_service.dart';
import '../../../domain/models/device_permissions_status.dart';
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

  bool _disposed = false;

  bool _hasLocationPermission = false;
  bool get hasLocationPermission => _hasLocationPermission;

  bool _hasBackgroundPermission = false;
  bool get hasBackgroundPermission => _hasBackgroundPermission;

  bool _isIgnoringBatteryOptimizations = true;
  bool get isIgnoringBatteryOptimizations => _isIgnoringBatteryOptimizations;

  DevicePermissionsStatus _permissionsStatus = const DevicePermissionsStatus();
  DevicePermissionsStatus get permissionsStatus => _permissionsStatus;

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

  bool _persistTestModalsToDb = false;
  bool get persistTestModalsToDb => _persistTestModalsToDb;

  int _pendingUploadsCount = 0;
  int get pendingUploadsCount => _pendingUploadsCount;

  bool _isTestOfflineBanner = false;
  bool get isTestOfflineBanner => _isTestOfflineBanner;

  bool _offlineBannerDismissed = false;
  bool get shouldShowOfflineBanner =>
      !_offlineBannerDismissed &&
      (_pendingUploadsCount > 0 || _isTestOfflineBanner);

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
  double? _pendingCameraZoom;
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

  double? consumePendingCameraZoom() {
    final zoom = _pendingCameraZoom;
    _pendingCameraZoom = null;
    return zoom;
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
      focusPendingConfirmation();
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
    if (_pendingConfirmation != null) {
      focusPendingConfirmation();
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

  void setPersistTestModalsToDb(bool value) {
    _persistTestModalsToDb = value;
    notifyListeners();
  }

  void focusPendingConfirmation() {
    final pending = _pendingConfirmation;
    if (pending == null) return;
    _pendingCameraTarget = (lat: pending.latitude, lon: pending.longitude);
    _pendingCameraZoom = 17.6;
    notifyListeners();
  }

  Future<void> updatePendingConfirmationLocation({
    required double latitude,
    required double longitude,
  }) async {
    final pending = _pendingConfirmation;
    if (pending == null) return;
    final resolvedAddress = await _geocodingService.reverseGeocode(
      latitude: latitude,
      longitude: longitude,
    );
    final updated = pending.copyWith(
      latitude: latitude,
      longitude: longitude,
      accuracyM: 5.0,
      addressLabel: resolvedAddress,
    );
    _pendingConfirmation = updated;
    await _storage.savePendingConfirmation(updated);
    await _storage.appendDebugLog(
      '${updated.isTest ? '[TEST MODALES] ' : ''}Punto pendiente ajustado manualmente'
      '${resolvedAddress != null ? ' ($resolvedAddress)' : ''}.',
    );
    _debugLogs = await _storage.loadDebugLogs();
    focusPendingConfirmation();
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
        focusPendingConfirmation();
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
    if (!isDemoMode && !kIsWeb) {
      await SupabaseService.ensureFreshSession(storage: _storage);
    }
    await refreshPermissionState();
    _pendingConfirmation = await _storage.loadPendingConfirmation();
    if (!_isPaused && _hasLocationPermission) {
      final started = await _trackingService.startIfPermitted();
      _isBackgroundTrackingActive =
          started || await _trackingService.isRunning();
    } else {
      _isBackgroundTrackingActive = false;
    }
    await refreshParkings();
    if (_pendingConfirmation != null) {
      focusPendingConfirmation();
    }
  }

  Future<void> refreshPermissionsDiagnostics() async {
    if (kIsWeb || isDemoMode) {
      _permissionsStatus = DevicePermissionsStatus(
        isPaused: _isPaused,
        isWebOrDemo: true,
      );
      notifyListeners();
      return;
    }

    var locationServiceEnabled = true;
    var fineGranted = _hasLocationPermission;
    var coarseGranted = _hasLocationPermission;
    var backgroundGranted = _hasBackgroundPermission;
    var ignoringBattery = _isIgnoringBatteryOptimizations;
    var activityGranted = await _storage.isActivityRecognitionGranted();
    var notificationsGranted = true;
    var btGranted = true;

    try {
      final native = await _deviceBridge.getPermissionDiagnostics();
      if (native != null) {
        locationServiceEnabled = native['locationServiceEnabled'] ?? true;
        fineGranted = native['fineLocationGranted'] ?? false;
        coarseGranted = native['coarseLocationGranted'] ?? false;
        backgroundGranted = native['backgroundLocationGranted'] ?? false;
        ignoringBattery = native['ignoringBatteryOptimizations'] ?? true;
        activityGranted = native['activityRecognitionGranted'] ?? false;
        notificationsGranted = native['notificationsGranted'] ?? true;
        btGranted = native['bluetoothConnectGranted'] ?? true;
      } else {
        locationServiceEnabled = await Geolocator.isLocationServiceEnabled();
        final perm = await Geolocator.checkPermission();
        coarseGranted =
            perm == LocationPermission.whileInUse ||
            perm == LocationPermission.always;
        fineGranted = coarseGranted;
        if (coarseGranted) {
          try {
            final acc = await Geolocator.getLocationAccuracy();
            fineGranted = acc == LocationAccuracyStatus.precise;
          } catch (_) {}
        }
        backgroundGranted = perm == LocationPermission.always;
        ignoringBattery = await _deviceBridge.isIgnoringBatteryOptimizations();
        try {
          final act =
              await ar.FlutterActivityRecognition.instance.checkPermission();
          activityGranted = act == ar.ActivityPermission.GRANTED;
        } catch (_) {
          final s = await Permission.activityRecognition.status;
          activityGranted = s.isGranted || s.isLimited;
        }
        final notif = await Permission.notification.status;
        notificationsGranted = notif.isGranted || notif.isLimited;
        final bt = await Permission.bluetoothConnect.status;
        btGranted = bt.isGranted || bt.isLimited;
      }
    } catch (_) {}

    if (_disposed) return;
    await _storage.setActivityRecognitionGranted(activityGranted);
    final running = await _trackingService.isRunning();
    if (_disposed) return;
    _hasLocationPermission = fineGranted || coarseGranted;
    _hasBackgroundPermission = backgroundGranted;
    _isIgnoringBatteryOptimizations = ignoringBattery;
    _isBackgroundTrackingActive = running;

    _permissionsStatus = DevicePermissionsStatus(
      locationServiceEnabled: locationServiceEnabled,
      fineLocationGranted: fineGranted,
      coarseLocationGranted: coarseGranted,
      backgroundLocationGranted: backgroundGranted,
      ignoringBatteryOptimizations: ignoringBattery,
      activityRecognitionGranted: activityGranted,
      notificationsGranted: notificationsGranted,
      bluetoothConnectGranted: btGranted,
      hasAnyBluetoothBinding: _btBindings.isNotEmpty,
      isBackgroundServiceRunning: running,
      isPaused: _isPaused,
      isWebOrDemo: false,
    );
    notifyListeners();
  }

  Future<void> openLocationSettings() => _deviceBridge.openLocationSettings();

  Future<void> openNotificationSettings() =>
      _deviceBridge.openNotificationSettings();

  Future<void> restartBackgroundService() async {
    await _trackingService.stop();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await _trackingService.startIfPermitted();
    await refreshPermissionsDiagnostics();
  }

  Future<void> refreshPermissionState() async {
    final perm = await Geolocator.checkPermission();
    _hasLocationPermission = perm == LocationPermission.whileInUse ||
        perm == LocationPermission.always;
    _hasBackgroundPermission = perm == LocationPermission.always;
    _isIgnoringBatteryOptimizations =
        await _deviceBridge.isIgnoringBatteryOptimizations();
    if (isDemoMode) {
      _permissionsStatus = DevicePermissionsStatus(
        isPaused: _isPaused,
        isWebOrDemo: true,
      );
    } else if (!kIsWeb && !_isPaused && _hasLocationPermission) {
      try {
        final act =
            await ar.FlutterActivityRecognition.instance.checkPermission();
        await _storage.setActivityRecognitionGranted(
          act == ar.ActivityPermission.GRANTED,
        );
      } catch (_) {}
      _isBackgroundTrackingActive = await _trackingService.isRunning();
      unawaited(refreshPermissionsDiagnostics());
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
      _pendingUploadsCount = (await _storage.loadPendingUploads()).length;
      if (_pendingUploadsCount > 0) {
        _offlineBannerDismissed = false;
      }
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

  ({double lat, double lon}) _referenceTestCoordinates() {
    final latest = selectedLatestParking;
    if (latest != null) {
      // Ligeramente desplazado (~35 m) para apreciar el centrado y el aura pulsante.
      return (lat: latest.latitude + 0.00032, lon: latest.longitude + 0.00022);
    }
    final userLoc = initialUserLocation;
    if (userLoc != null) {
      return (lat: userLoc.latitude, lon: userLoc.longitude);
    }
    return (lat: 40.42250, lon: -3.68600);
  }

  Future<void> triggerTestSingleVehiclePrompt() async {
    final baseVehicle = _selectedVehicle ?? _vehicles.firstOrNull;
    if (baseVehicle == null) {
      _statusMessage = 'Añade primero un vehículo para probar este modal.';
      notifyListeners();
      return;
    }
    final coords = _referenceTestCoordinates();
    final address = await _geocodingService.reverseGeocode(
      latitude: coords.lat,
      longitude: coords.lon,
    );
    final confirmation = PendingParkingConfirmation(
      id: 'test_single_${DateTime.now().millisecondsSinceEpoch}',
      latitude: coords.lat,
      longitude: coords.lon,
      accuracyM: 6.0,
      parkedAt: DateTime.now(),
      candidateVehicles: [
        VehicleSnapshot(
          id: baseVehicle.id,
          name: baseVehicle.name,
          colorHex: baseVehicle.colorHex,
          iconKey: baseVehicle.iconKey,
          lastLatitude: selectedLatestParking?.latitude,
          lastLongitude: selectedLatestParking?.longitude,
        ),
      ],
      addressLabel: address ?? 'Ubicación de prueba',
      locationNote: '[TEST MODALES] Confirmación de 1 vehículo',
      isTest: true,
    );
    await _storage.savePendingConfirmation(confirmation);
    await _storage.appendDebugLog(
      '[TEST MODALES] Lanzada confirmación de 1 vehículo (${baseVehicle.name}).',
    );
    _pendingConfirmation = confirmation;
    _debugLogs = await _storage.loadDebugLogs();
    focusPendingConfirmation();
    await NotificationService.showAmbiguousParkingPrompt(confirmation);
    notifyListeners();
  }

  Future<void> triggerTestMultiVehiclePrompt() async {
    final coords = _referenceTestCoordinates();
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

    if (candidates.length < 2) {
      candidates.add(
        const VehicleSnapshot(
          id: 'test-dummy-suv',
          name: 'SUV Blanco (prueba)',
          colorHex: '#FFFFFF',
          iconKey: 'suv',
        ),
      );
    }
    if (candidates.length < 3) {
      candidates.add(
        const VehicleSnapshot(
          id: 'test-dummy-moto',
          name: 'Moto Naranja (prueba)',
          colorHex: '#EA580C',
          iconKey: 'moto',
        ),
      );
    }

    final address = await _geocodingService.reverseGeocode(
      latitude: coords.lat,
      longitude: coords.lon,
    );
    final confirmation = PendingParkingConfirmation(
      id: 'test_multi_${DateTime.now().millisecondsSinceEpoch}',
      latitude: coords.lat,
      longitude: coords.lon,
      accuracyM: 6.0,
      parkedAt: DateTime.now(),
      candidateVehicles: candidates,
      addressLabel: address ?? 'Ubicación de prueba',
      locationNote: '[TEST MODALES] Conflicto entre varios vehículos',
      isTest: true,
    );
    await _storage.savePendingConfirmation(confirmation);
    await _storage.appendDebugLog(
      '[TEST MODALES] Lanzada confirmación de ${candidates.length} vehículos.',
    );
    _pendingConfirmation = confirmation;
    _debugLogs = await _storage.loadDebugLogs();
    focusPendingConfirmation();
    await NotificationService.showAmbiguousParkingPrompt(confirmation);
    notifyListeners();
  }

  Future<void> triggerTestOfflineBanner() async {
    _isTestOfflineBanner = true;
    _offlineBannerDismissed = false;
    await _storage.appendDebugLog(
      '[TEST MODALES] Mostrado aviso de «Sin conexión / cola pendiente».',
    );
    _debugLogs = await _storage.loadDebugLogs();
    notifyListeners();
  }

  void dismissOfflineBanner() {
    _offlineBannerDismissed = true;
    _isTestOfflineBanner = false;
    notifyListeners();
  }

  Future<void> retryPendingUploads() async {
    if (_isTestOfflineBanner && _pendingUploadsCount == 0) {
      await _storage.appendDebugLog(
        '[TEST MODALES] Reintento simulado de cola offline completado.',
      );
      _debugLogs = await _storage.loadDebugLogs();
      _isTestOfflineBanner = false;
      _statusMessage = '[TEST MODALES] Cola offline reintentada correctamente.';
      notifyListeners();
      return;
    }
    await refreshParkings();
  }

  Future<void> triggerTestAutoParkedNotice() async {
    final name = _selectedVehicle?.name ?? 'Vehículo de prueba';
    await _storage.appendDebugLog(
      '[TEST MODALES] Lanzado aviso automático de aparcamiento ($name).',
    );
    _debugLogs = await _storage.loadDebugLogs();
    await NotificationService.showAutoParkedNotice('[PRUEBA] $name');
    _statusMessage = '[TEST MODALES] Aviso automático mostrado para $name.';
    notifyListeners();
  }

  Future<void> triggerDemoMultiVehiclePrompt() =>
      triggerTestMultiVehiclePrompt();

  Future<void> resolvePendingConfirmation(String vehicleId) async {
    final pending = _pendingConfirmation;
    if (pending == null) return;

    final matchedName = pending.candidateVehicles
        .where((v) => v.id == vehicleId)
        .firstOrNull
        ?.name ??
        'Vehículo';

    if (pending.isTest && !_persistTestModalsToDb) {
      _foregroundDetector.clearResumeWindow();
      await _storage.savePendingConfirmation(null);
      await NotificationService.cancelAmbiguousPrompt();
      await _trackingService.notifyConfirmationResolved();
      await _storage.appendDebugLog(
        '[TEST MODALES] Confirmado "$matchedName" (sin guardar en Supabase).',
      );
      _pendingConfirmation = null;
      _debugLogs = await _storage.loadDebugLogs();
      _statusMessage =
          '[TEST MODALES] Confirmación de $matchedName probada sin alterar datos reales.';
      notifyListeners();
      return;
    }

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
      if (pending.isTest) {
        await _storage.appendDebugLog(
          '[TEST MODALES] Confirmado "$matchedName" (guardado real en Supabase).',
        );
      }
      _pendingConfirmation = null;
      _pendingCameraTarget = (lat: pending.latitude, lon: pending.longitude);
      _pendingCameraZoom = 17.0;
      await refreshParkings();
      _statusMessage = pending.isTest
          ? '[TEST MODALES] Aparcamiento de prueba guardado para $matchedName.'
          : 'Aparcamiento asignado correctamente.';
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
    final pending = _pendingConfirmation;
    final prefix = pending?.isTest == true ? '[TEST MODALES] ' : '';
    _foregroundDetector.clearResumeWindow();
    await _storage.savePendingConfirmation(null);
    await _storage.appendDebugLog(
      '${prefix}Descartado: no se ha cogido ningún vehículo.',
    );
    await NotificationService.cancelAmbiguousPrompt();
    await _trackingService.notifyConfirmationResolved();
    _pendingConfirmation = null;
    _debugLogs = await _storage.loadDebugLogs();
    _statusMessage =
        '${prefix}Descartado: no se ha modificado la ubicación de ningún vehículo.';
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

  /// Limpia el estado en memoria. Solo detiene el servicio y borra los datos locales
  /// cuando [wipeLocalData] es `true` (cierre de sesión explícito).
  Future<void> clearSession({bool wipeLocalData = true}) async {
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
    _pendingCameraZoom = null;
    _pendingCameraBounds = null;
    _isPaused = false;
    _isBackgroundTrackingActive = false;
    _isIgnoringBatteryOptimizations = true;
    _permissionsStatus = const DevicePermissionsStatus();
    _currentSpeedKmh = null;
    _isSimulatingDrive = false;
    _isCalculatingRoute = false;
    _persistTestModalsToDb = false;
    _pendingUploadsCount = 0;
    _isTestOfflineBanner = false;
    _offlineBannerDismissed = false;
    _isBusy = false;

    if (wipeLocalData) {
      try {
        await _trackingService.stop();
      } catch (_) {}
      await _storage.clearUserData();
    }
    notifyListeners();
  }

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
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
