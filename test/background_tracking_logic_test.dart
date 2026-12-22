import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:pincoche/data/repositories/demo_repositories.dart';
import 'package:pincoche/data/services/reverse_geocoding_service.dart';
import 'package:pincoche/data/services/tracking_storage_service.dart';
import 'package:pincoche/domain/models/parking_detection.dart';
import 'package:pincoche/domain/models/parking_location.dart';
import 'package:pincoche/features/tracking/background_tracking_service.dart';
import 'package:pincoche/ui/features/map/map_view_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeBackgroundTrackingService extends BackgroundTrackingService {
  _FakeBackgroundTrackingService({required super.storage});

  @override
  Stream<Map<String, dynamic>?> onEvent(String method) =>
      const Stream<Map<String, dynamic>?>.empty();

  @override
  Future<void> configure() async {}

  @override
  Future<bool> isRunning() async => false;

  @override
  Future<void> syncVehicles(List<VehicleSnapshot> vehicles) async {}

  @override
  Future<void> setPaused(bool paused) async {}

  @override
  Future<bool> startIfPermitted() async => false;

  @override
  Future<void> notifyConfirmationResolved() async {}
}

PendingParkingUpload _buildUpload(String id, {String vehicleId = 'car-1'}) {
  return PendingParkingUpload(
    id: id,
    vehicleId: vehicleId,
    vehicleName: 'Golf Gris',
    latitude: 40.4192,
    longitude: -3.6887,
    accuracyM: 6.0,
    source: 'auto',
    parkedAt: DateTime.utc(2026, 12, 13, 10, 0),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('desiredGpsPowerMode alterna entre bajo consumo y alta precisión', () {
    expect(
      desiredGpsPowerMode(
        state: ParkingTrackerState.idleAway,
        motionHint: MotionHint.unknown,
      ),
      GpsPowerMode.lowPower,
    );
    expect(
      desiredGpsPowerMode(
        state: ParkingTrackerState.idleAway,
        motionHint: MotionHint.still,
      ),
      GpsPowerMode.lowPower,
    );
    expect(
      desiredGpsPowerMode(
        state: ParkingTrackerState.idleAway,
        motionHint: MotionHint.walking,
      ),
      GpsPowerMode.lowPower,
    );
    expect(
      desiredGpsPowerMode(
        state: ParkingTrackerState.idleAway,
        motionHint: MotionHint.inVehicle,
      ),
      GpsPowerMode.highAccuracy,
    );
    expect(
      desiredGpsPowerMode(
        state: ParkingTrackerState.nearVehicle,
        motionHint: MotionHint.still,
      ),
      GpsPowerMode.highAccuracy,
    );
    expect(
      desiredGpsPowerMode(
        state: ParkingTrackerState.driving,
        motionHint: MotionHint.inVehicle,
      ),
      GpsPowerMode.highAccuracy,
    );
    expect(
      desiredGpsPowerMode(
        state: ParkingTrackerState.parkingCandidate,
        motionHint: MotionHint.walking,
      ),
      GpsPowerMode.highAccuracy,
    );
  });

  test('buildAndroidLocationSettings devuelve parámetros esperados por modo', () {
    final low = buildAndroidLocationSettings(GpsPowerMode.lowPower);
    expect(low.accuracy, LocationAccuracy.medium);
    expect(low.distanceFilter, 25);
    expect(low.intervalDuration, const Duration(seconds: 20));

    final high = buildAndroidLocationSettings(GpsPowerMode.highAccuracy);
    expect(high.accuracy, LocationAccuracy.high);
    expect(high.distanceFilter, 0);
    expect(high.intervalDuration, const Duration(seconds: 4));
  });

  test('isPendingSatisfiedByParkings detecta aparcamiento reciente de acompañante y respeta umbrales', () {
    final tParked = DateTime.utc(2026, 12, 13, 12, 0);
    final pending = PendingParkingConfirmation(
      id: 'p-1',
      latitude: 40.42000,
      longitude: -3.69000,
      accuracyM: 8.0,
      parkedAt: tParked,
      candidateVehicles: const [
        VehicleSnapshot(
          id: 'car-1',
          name: 'Golf Gris',
          colorHex: '#6B7280',
        ),
      ],
    );

    // Mismo coche a 20 m y 1 minuto -> ya registrado por acompañante
    expect(
      isPendingSatisfiedByParkings(
        pending: pending,
        recentParkings: [
          ParkingLocation(
            id: 'loc-1',
            vehicleId: 'car-1',
            latitude: 40.42015,
            longitude: -3.69000,
            accuracyM: 6.0,
            source: ParkingSource.auto,
            parkedAt: tParked.add(const Duration(minutes: 1)),
          ),
        ],
      ),
      isTrue,
    );

    // Otro coche distinto -> false
    expect(
      isPendingSatisfiedByParkings(
        pending: pending,
        recentParkings: [
          ParkingLocation(
            id: 'loc-2',
            vehicleId: 'car-2',
            latitude: 40.42000,
            longitude: -3.69000,
            accuracyM: 6.0,
            source: ParkingSource.auto,
            parkedAt: tParked,
          ),
        ],
      ),
      isFalse,
    );

    // Mismo coche pero > 120 m o > 10 min -> false
    expect(
      isPendingSatisfiedByParkings(
        pending: pending,
        recentParkings: [
          ParkingLocation(
            id: 'loc-3',
            vehicleId: 'car-1',
            latitude: 40.42300, // > 300 m
            longitude: -3.69000,
            accuracyM: 6.0,
            source: ParkingSource.auto,
            parkedAt: tParked,
          ),
          ParkingLocation(
            id: 'loc-4',
            vehicleId: 'car-1',
            latitude: 40.42000,
            longitude: -3.69000,
            accuracyM: 6.0,
            source: ParkingSource.auto,
            parkedAt: tParked.add(const Duration(minutes: 15)),
          ),
        ],
      ),
      isFalse,
    );
  });

  test('ReverseGeocodingService.formatAddressFromNominatim formatea calle y barrio', () {
    expect(
      ReverseGeocodingService.formatAddressFromNominatim({
        'address': {
          'road': 'Calle de Alcalá',
          'house_number': '102',
          'neighbourhood': 'Goya',
          'city': 'Madrid',
        },
      }),
      'Calle de Alcalá 102, Goya',
    );
    expect(
      ReverseGeocodingService.formatAddressFromNominatim({
        'display_name': 'Plaza Mayor, Centro, Madrid, España',
      }),
      'Plaza Mayor, Centro',
    );
  });

  test('TrackingStorageService encola, deduplica, limita a 20 y borra', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = TrackingStorageService();

    for (var i = 1; i <= 25; i++) {
      await storage.enqueuePendingUpload(_buildUpload('u-$i'));
    }

    var queued = await storage.loadPendingUploads();
    expect(queued.length, 20);
    expect(queued.first.id, 'u-6');
    expect(queued.last.id, 'u-25');

    // Reencolar un ID existente lo mueve al final sin duplicar.
    await storage.enqueuePendingUpload(_buildUpload('u-10'));
    queued = await storage.loadPendingUploads();
    expect(queued.length, 20);
    expect(queued.where((u) => u.id == 'u-10').length, 1);
    expect(queued.last.id, 'u-10');

    await storage.removePendingUpload('u-10');
    queued = await storage.loadPendingUploads();
    expect(queued.length, 19);
    expect(queued.any((u) => u.id == 'u-10'), isFalse);
  });

  test('flushPendingParkingUploads vacía en éxito y detiene ante primer fallo', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = TrackingStorageService();

    await storage.enqueuePendingUpload(_buildUpload('p1'));
    await storage.enqueuePendingUpload(_buildUpload('p2'));
    await storage.enqueuePendingUpload(_buildUpload('p3'));

    final attempts = <String>[];
    final partial = await flushPendingParkingUploads(
      storage: storage,
      uploader: (item) async {
        attempts.add(item.id);
        if (item.id == 'p2') {
          throw Exception('Sin red');
        }
      },
    );

    expect(attempts, ['p1', 'p2']);
    expect(partial.map((e) => e.id).toList(), ['p1']);
    final remaining = await storage.loadPendingUploads();
    expect(remaining.map((e) => e.id).toList(), ['p2', 'p3']);

    // Segundo intento ya con conexión: sube p2 y p3 y vacía la cola.
    final second = await flushPendingParkingUploads(
      storage: storage,
      uploader: (_) async {},
    );
    expect(second.map((e) => e.id).toList(), ['p2', 'p3']);
    expect(await storage.loadPendingUploads(), isEmpty);
  });

  test('MapViewModel.refreshParkings vacía cola offline cuando no es demo', () async {
    const geolocatorChannel = MethodChannel('flutter.baseflow.com/geolocator');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(geolocatorChannel, (call) async {
      if (call.method == 'checkPermission') {
        return 0; // LocationPermission.denied
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(geolocatorChannel, null);
    });
    SharedPreferences.setMockInitialValues({});

    final storage = TrackingStorageService();
    final tracking = _FakeBackgroundTrackingService(storage: storage);
    final groupRepo = DemoGroupRepository();
    final parkingRepo = DemoParkingRepository();
    final groups = await groupRepo.fetchMyGroups();
    final vehicles = await groupRepo.fetchVehiclesForGroups([groups.first.id]);
    final targetVehicle = vehicles.first;

    await storage.enqueuePendingUpload(
      PendingParkingUpload(
        id: 'offline-1',
        vehicleId: targetVehicle.id,
        vehicleName: targetVehicle.name,
        latitude: 40.43123,
        longitude: -3.70123,
        accuracyM: 5.5,
        source: 'auto',
        parkedAt: DateTime.utc(2026, 12, 13, 12, 0),
      ),
    );

    final vm = MapViewModel(
      parkingRepository: parkingRepo,
      storage: storage,
      trackingService: tracking,
      isDemoMode: false,
    );
    addTearDown(vm.dispose);

    await vm.initialize(vehicles);

    expect(await storage.loadPendingUploads(), isEmpty);
    final latest = vm.parkingsByVehicle[targetVehicle.id]!.first;
    expect(latest.latitude, closeTo(40.43123, 1e-6));
    expect(latest.longitude, closeTo(-3.70123, 1e-6));
  });

  test('filterMovedPartnerCandidates descarta el vehículo movido por otro familiar durante el trayecto', () {
    final tripStart = DateTime.utc(2026, 12, 15, 10, 0);
    final pending = PendingParkingConfirmation(
      id: 'amb-1',
      latitude: 40.4400,
      longitude: -3.7200,
      accuracyM: 6.0,
      parkedAt: tripStart.add(const Duration(minutes: 15)),
      tripStartedAt: tripStart,
      candidateVehicles: const [
        VehicleSnapshot(
          id: 'golf',
          name: 'Golf',
          colorHex: '#6B7280',
          lastLatitude: 40.4168,
          lastLongitude: -3.7038,
        ),
        VehicleSnapshot(
          id: 'polo',
          name: 'Polo',
          colorHex: '#2563EB',
          lastLatitude: 40.41682,
          lastLongitude: -3.70382,
        ),
      ],
    );

    // Polo fue movido a otro barrio (> 150 m) tras iniciar nuestro viaje -> queda solo Golf
    final filtered = filterMovedPartnerCandidates(
      pending: pending,
      recentByVehicle: {
        'golf': [
          ParkingLocation(
            id: 'old-g',
            vehicleId: 'golf',
            latitude: 40.4168,
            longitude: -3.7038,
            accuracyM: 6.0,
            source: ParkingSource.auto,
            parkedAt: tripStart.subtract(const Duration(hours: 2)),
          ),
        ],
        'polo': [
          ParkingLocation(
            id: 'new-p',
            vehicleId: 'polo',
            latitude: 40.4300,
            longitude: -3.6800,
            accuracyM: 6.0,
            source: ParkingSource.auto,
            parkedAt: tripStart.add(const Duration(minutes: 5)),
          ),
        ],
      },
    );
    expect(filtered.map((v) => v.id).toList(), ['golf']);
  });

  test('TrackingStorageService limpia ventana de reanudación y gestiona vinculación Bluetooth', () async {
    SharedPreferences.setMockInitialValues({
      'pincoche_bt_connected_devices': '{"AA:BB:CC:11:22:33":"VW_BT"}',
      'pincoche_bt_last_event':
          '{"type":"disconnected","address":"AA:BB:CC:11:22:33","name":"VW_BT","timestamp_ms":1765792800000}',
    });
    final storage = TrackingStorageService();

    await storage.saveDetectorState({
      'state': 'idleAway',
      'recent_prompted_at': DateTime.utc(2026, 12, 15, 10, 0).toIso8601String(),
      'recent_prompt_candidates': <Map<String, dynamic>>[],
      'resume_driving_since': DateTime.utc(2026, 12, 15, 10, 1).toIso8601String(),
    });
    await storage.clearDetectorResumeWindow();
    final stateAfterClear = await storage.loadDetectorState();
    expect(stateAfterClear?['recent_prompted_at'], isNull);
    expect(stateAfterClear?['resume_driving_since'], isNull);

    await storage.saveBluetoothBinding(
      'car-1',
      const BluetoothCarBinding(address: 'AA:BB:CC:11:22:33', name: 'VW_BT'),
    );
    final bindings = await storage.loadBluetoothBindings();
    expect(bindings['car-1']?.name, 'VW_BT');

    final btRuntime = await storage.loadBluetoothRuntimeState();
    expect(btRuntime.connectedAddresses, contains('aa:bb:cc:11:22:33'));
    expect(btRuntime.lastDisconnectedAddress, 'aa:bb:cc:11:22:33');
    expect(btRuntime.lastDisconnectedAt, isNotNull);

    // Logs con fecha completa YYYY-MM-DD HH:mm:ss y sin límite de 300 líneas
    await storage.appendDebugLog('Evento alfa de prueba');
    final logs = await storage.loadDebugLogs();
    expect(
      logs.first,
      matches(RegExp(r'^\[\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\] Evento alfa de prueba$')),
    );

    for (var i = 0; i < 340; i++) {
      await storage.appendDebugLog('Evento #$i');
    }
    expect((await storage.loadDebugLogs()).length, 341);

    // Compactación de líneas consecutivas de sincronización periódica
    await storage.clearDebugLogs();
    await storage.appendDebugLog(
      'Sincronización en segundo plano: 1 vehículos actualizados.',
    );
    await storage.appendDebugLog(
      'Sincronización en segundo plano: 1 vehículos actualizados.',
    );
    await storage.appendDebugLog(
      'Sincronización en segundo plano: 1 vehículos actualizados.',
    );
    final compacted = await storage.loadDebugLogs();
    expect(compacted.length, 1);
    expect(compacted.first, contains('(3 veces · desde ['));
    expect(compacted.first, contains('] hasta ['));

    final legacyCompacted = TrackingStorageService.compactConsecutiveSyncLogs([
      '[2026-12-22 18:16:22] Sincronización en segundo plano: 1 vehículos actualizados.',
      '[2026-12-22 18:01:19] Sincronización en segundo plano: 1 vehículos actualizados.',
      '[2026-12-22 17:46:15] Sincronización en segundo plano: 1 vehículos actualizados.',
      '[2026-12-22 06:41:11] GPS: modo alta precisión (4 s / 0 m).',
    ]);
    expect(legacyCompacted.length, 2);
    expect(
      legacyCompacted.first,
      '[2026-12-22 18:16:22] Sincronización en segundo plano: 1 vehículos actualizados (3 veces · desde [2026-12-22 17:46:15] hasta [2026-12-22 18:16:22]).',
    );
    expect(
      legacyCompacted.last,
      '[2026-12-22 06:41:11] GPS: modo alta precisión (4 s / 0 m).',
    );

    await storage.setActivityRecognitionGranted(true);
    expect(await storage.isActivityRecognitionGranted(), isTrue);

    await storage.setDrivingWakeLock(true);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('pincoche_wakelock_active'), isTrue);
    expect(prefs.getInt('pincoche_wakelock_renew_ms'), isNotNull);
  });

  test('clearSession(wipeLocalData: false) conserva confirmación pendiente y logs; test modals no alteran BD por defecto', () async {
    const geolocatorChannel = MethodChannel('flutter.baseflow.com/geolocator');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(geolocatorChannel, (call) async {
      if (call.method == 'checkPermission') return 0;
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(geolocatorChannel, null);
    });
    SharedPreferences.setMockInitialValues({});

    final storage = TrackingStorageService();
    final tracking = _FakeBackgroundTrackingService(storage: storage);
    final groupRepo = DemoGroupRepository();
    final parkingRepo = DemoParkingRepository();
    final groups = await groupRepo.fetchMyGroups();
    final vehicles = await groupRepo.fetchVehiclesForGroups([groups.first.id]);

    final vm = MapViewModel(
      parkingRepository: parkingRepo,
      storage: storage,
      trackingService: tracking,
      isDemoMode: true,
    );
    addTearDown(vm.dispose);

    await vm.initialize(vehicles);
    final originalLat = vm.selectedLatestParking!.latitude;

    // 1. Lanzar test de modal 1 vehículo -> centra cámara en el punto pendiente con zoom 17.6
    await vm.triggerTestSingleVehiclePrompt();
    expect(vm.pendingConfirmation?.isTest, isTrue);
    final target = vm.consumePendingCameraTarget();
    expect(target?.lat, closeTo(vm.pendingConfirmation!.latitude, 1e-6));
    expect(vm.consumePendingCameraZoom(), 17.6);

    // 2. Pérdida involuntaria de sesión NO borra confirmación pendiente ni logs
    await vm.clearSession(wipeLocalData: false);
    expect(await storage.loadPendingConfirmation(), isNotNull);
    expect(await storage.loadDebugLogs(), isNotEmpty);

    // 3. Al re-entrar recupera la confirmación pendiente y enfoca de nuevo
    await vm.initialize(vehicles);
    expect(vm.pendingConfirmation, isNotNull);
    expect(vm.consumePendingCameraTarget(), isNotNull);

    // 4. Ajustar punto y confirmar con persistTestModalsToDb == false NO altera aparcamiento real
    await vm.updatePendingConfirmationLocation(
      latitude: originalLat + 0.001,
      longitude: vm.selectedLatestParking!.longitude + 0.001,
    );
    expect(vm.persistTestModalsToDb, isFalse);
    await vm.resolvePendingConfirmation(vehicles.first.id);
    expect(vm.pendingConfirmation, isNull);
    expect(vm.selectedLatestParking!.latitude, closeTo(originalLat, 1e-6));
    expect(
      (await storage.loadDebugLogs()).any((l) => l.contains('[TEST MODALES]')),
      isTrue,
    );
  });
}
