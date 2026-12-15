import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pincoche/data/repositories/demo_repositories.dart';
import 'package:pincoche/data/services/tracking_storage_service.dart';
import 'package:pincoche/data/services/walking_route_service.dart';
import 'package:pincoche/domain/models/parking_detection.dart';
import 'package:pincoche/domain/models/vehicle.dart';
import 'package:pincoche/domain/models/walking_route.dart';
import 'package:pincoche/features/tracking/background_tracking_service.dart';
import 'package:pincoche/ui/features/map/map_view_model.dart';

class _FakeWalkingRouteService extends WalkingRouteService {
  @override
  Future<WalkingRoute> fetchWalkingRoute({
    required String vehicleId,
    required String vehicleName,
    required RoutePoint origin,
    required RoutePoint destination,
  }) async {
    return WalkingRoute(
      vehicleId: vehicleId,
      vehicleName: vehicleName,
      origin: origin,
      destination: destination,
      points: [
        origin,
        RoutePoint(
          latitude: (origin.latitude + destination.latitude) / 2,
          longitude: (origin.longitude + destination.longitude) / 2,
        ),
        destination,
      ],
      distanceMeters: 350,
      durationSeconds: 260,
      steps: [
        RouteStep(
          instruction: 'Inicia la ruta a pie',
          distanceMeters: 350,
          durationSeconds: 260,
          maneuverType: 'depart',
          location: origin,
        ),
        RouteStep(
          instruction: 'Has llegado a tu vehículo',
          distanceMeters: 0,
          durationSeconds: 0,
          maneuverType: 'arrive',
          location: destination,
        ),
      ],
    );
  }
}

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
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('selectVehicle fija destino de cámara al último aparcamiento', () async {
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
    final unparked = Vehicle(
      id: 'demo-car-empty',
      groupId: groups.first.id,
      name: 'Coche Nuevo',
      colorHex: '#111827',
      iconKey: 'car',
      createdAt: DateTime(2026, 12, 1),
    );
    final allVehicles = [...vehicles, unparked];

    final vm = MapViewModel(
      parkingRepository: parkingRepo,
      storage: storage,
      trackingService: tracking,
      isDemoMode: true,
    );
    addTearDown(vm.dispose);

    await vm.initialize(allVehicles);
    vm.consumePendingCameraTarget();
    vm.consumeStatusMessage();

    final golfGris = allVehicles[0];
    final poloAzul = allVehicles[1];

    await vm.selectVehicle(poloAzul);
    expect(vm.selectedVehicle?.id, poloAzul.id);
    final poloTarget = vm.consumePendingCameraTarget();
    expect(poloTarget, isNotNull);
    expect(poloTarget!.lat, closeTo(40.42280, 1e-6));
    expect(poloTarget.lon, closeTo(-3.68450, 1e-6));

    await vm.selectVehicle(golfGris);
    expect(vm.selectedVehicle?.id, golfGris.id);
    final golfTarget = vm.consumePendingCameraTarget();
    expect(golfTarget, isNotNull);
    expect(golfTarget!.lat, closeTo(40.41920, 1e-6));
    expect(golfTarget.lon, closeTo(-3.68870, 1e-6));

    // Volver a pulsar el mismo vehículo ya seleccionado también recentra la cámara
    await vm.selectVehicle(golfGris);
    final recenterTarget = vm.consumePendingCameraTarget();
    expect(recenterTarget, isNotNull);
    expect(recenterTarget!.lat, closeTo(40.41920, 1e-6));
    expect(recenterTarget.lon, closeTo(-3.68870, 1e-6));

    // Un vehículo sin aparcamientos no mueve la cámara y muestra aviso
    await vm.selectVehicle(unparked);
    expect(vm.consumePendingCameraTarget(), isNull);
    expect(
      vm.consumeStatusMessage(),
      contains('aún no tiene aparcamiento registrado'),
    );
  });

  test('startWalkingRouteToSelectedVehicle calcula y limpia ruta en app', () async {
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

    final vm = MapViewModel(
      parkingRepository: parkingRepo,
      storage: storage,
      trackingService: tracking,
      routeService: _FakeWalkingRouteService(),
      isDemoMode: true,
    );
    addTearDown(vm.dispose);

    await vm.initialize(vehicles);
    vm.consumePendingCameraTarget();

    await vm.startWalkingRouteToSelectedVehicle();

    expect(vm.activeRoute, isNotNull);
    expect(vm.activeRoute!.vehicleId, vehicles.first.id);
    expect(vm.myPosition, isNotNull);
    expect(vm.consumePendingCameraBounds(), isNotNull);

    // Cambiar de vehículo limpia la ruta activa
    await vm.selectVehicle(vehicles[1]);
    expect(vm.activeRoute, isNull);

    // Calcular nueva ruta y limpiarla manualmente
    await vm.startWalkingRouteToSelectedVehicle();
    expect(vm.activeRoute?.vehicleId, vehicles[1].id);
    vm.clearActiveRoute();
    expect(vm.activeRoute, isNull);
  });

  test('parkSelectedVehicleAt fija posición marcada en mapa y refreshParkings cierra aviso de acompañante', () async {
    const geolocatorChannel = MethodChannel('flutter.baseflow.com/geolocator');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(geolocatorChannel, (call) async {
      if (call.method == 'checkPermission') {
        return 0;
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(geolocatorChannel, null);
    });
    SharedPreferences.setMockInitialValues({});

    final storage = TrackingStorageService();
    await storage.saveLastUserPosition(41.3851, 2.1734);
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
    expect(vm.initialUserLocation?.latitude, closeTo(41.3851, 1e-6));
    expect(vm.initialUserLocation?.longitude, closeTo(2.1734, 1e-6));

    // Marcar ubicación manual en un punto concreto del mapa
    final saved = await vm.parkSelectedVehicleAt(
      latitude: 41.3902,
      longitude: 2.1540,
      addressLabel: 'Avinguda Diagonal 450, Barcelona',
    );
    expect(saved, isTrue);
    expect(vm.selectedLatestParking?.latitude, closeTo(41.3902, 1e-6));
    expect(vm.consumeStatusMessage(), contains('Avinguda Diagonal 450'));

    // Simular confirmación pendiente en esa misma ubicación recién aparcada por un acompañante
    await storage.savePendingConfirmation(
      PendingParkingConfirmation(
        id: 'cotravel-1',
        latitude: 41.39025,
        longitude: 2.15402,
        accuracyM: 7.0,
        parkedAt: DateTime.now(),
        candidateVehicles: [
          VehicleSnapshot(
            id: vehicles.first.id,
            name: vehicles.first.name,
            colorHex: vehicles.first.colorHex,
          ),
        ],
      ),
    );
    await vm.refreshParkings();
    expect(vm.pendingConfirmation, isNull);
    expect(await storage.loadPendingConfirmation(), isNull);

    // Expirar confirmación de > 3 h al refrescar
    await storage.savePendingConfirmation(
      PendingParkingConfirmation(
        id: 'old-expired',
        latitude: 41.39,
        longitude: 2.15,
        accuracyM: 6.0,
        parkedAt: DateTime.now().toUtc().subtract(const Duration(hours: 4)),
        candidateVehicles: [
          VehicleSnapshot(
            id: vehicles.first.id,
            name: vehicles.first.name,
            colorHex: vehicles.first.colorHex,
          ),
        ],
      ),
    );
    await vm.refreshParkings();
    expect(vm.pendingConfirmation, isNull);

    // No ejecutar detector de primer plano en móvil cuando el servicio de fondo está activo
    vm.setBackgroundTrackingActiveForTest(true);
    expect(vm.isBackgroundTrackingActive, isTrue);
  });
}
