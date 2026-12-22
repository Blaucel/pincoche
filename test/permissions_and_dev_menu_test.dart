import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pincoche/data/repositories/demo_repositories.dart';
import 'package:pincoche/data/services/device_bridge_service.dart';
import 'package:pincoche/data/services/tracking_storage_service.dart';
import 'package:pincoche/domain/models/parking_detection.dart';
import 'package:pincoche/features/tracking/background_tracking_service.dart';
import 'package:pincoche/ui/features/map/developer_menu_view.dart';
import 'package:pincoche/ui/features/map/map_view_model.dart';
import 'package:pincoche/ui/features/map/permissions_status_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeTrackingService extends BackgroundTrackingService {
  _FakeTrackingService({required super.storage});

  @override
  Stream<Map<String, dynamic>?> onEvent(String method) =>
      const Stream<Map<String, dynamic>?>.empty();

  @override
  Future<void> configure() async {}

  @override
  Future<bool> isRunning() async => true;

  @override
  Future<void> syncVehicles(List<VehicleSnapshot> vehicles) async {}

  @override
  Future<void> setPaused(bool paused) async {}

  @override
  Future<bool> startIfPermitted() async => true;
}

class _FakeDeviceBridge extends DeviceBridgeService {
  _FakeDeviceBridge(this.diag);
  final Map<String, bool> diag;

  @override
  Future<Map<String, bool>?> getPermissionDiagnostics() async => diag;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('PermissionsStatusView muestra los 8 elementos y resume pendientes', (
    WidgetTester tester,
  ) async {
    const geolocatorChannel = MethodChannel('flutter.baseflow.com/geolocator');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(geolocatorChannel, (call) async {
      if (call.method == 'checkPermission') return 3; // always
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(geolocatorChannel, null);
    });
    SharedPreferences.setMockInitialValues({});

    final storage = TrackingStorageService();
    final tracking = _FakeTrackingService(storage: storage);
    final bridge = _FakeDeviceBridge({
      'locationServiceEnabled': true,
      'fineLocationGranted': false,
      'coarseLocationGranted': true,
      'backgroundLocationGranted': true,
      'ignoringBatteryOptimizations': false,
      'activityRecognitionGranted': false,
      'notificationsGranted': true,
      'bluetoothConnectGranted': true,
    });

    final vm = MapViewModel(
      parkingRepository: DemoParkingRepository(),
      storage: storage,
      trackingService: tracking,
      deviceBridge: bridge,
      isDemoMode: false,
    );
    addTearDown(vm.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: PermissionsStatusView(
          viewModel: vm,
          onRequestLocationPermissions: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Estado de permisos y GPS'), findsOneWidget);
    expect(find.text('Faltan 3 ajustes recomendados'), findsOneWidget);
    expect(find.text('Ubicación del teléfono (GPS)'), findsOneWidget);
    expect(find.text('Ubicación precisa (exacta)'), findsOneWidget);
    expect(find.text('Ubicación en segundo plano'), findsOneWidget);
    expect(find.text('Ahorro de batería'), findsOneWidget);
    expect(find.text('Actividad física'), findsOneWidget);
    expect(find.text('Notificaciones'), findsOneWidget);
  });

  testWidgets('DeveloperMenuView muestra botones para todos los modales y desactiva guardado real por defecto', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final storage = TrackingStorageService();
    final vm = MapViewModel(
      parkingRepository: DemoParkingRepository(),
      storage: storage,
      trackingService: _FakeTrackingService(storage: storage),
      isDemoMode: true,
    );
    addTearDown(vm.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: DeveloperMenuView(
          viewModel: vm,
          onShowManualParkDialog: () {},
          onShowLongPressDialog: () {},
          onShowDisclosureDialog: () {},
          onShowUpdateDialog: () {},
          onSimulateSessionDrop: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(vm.persistTestModalsToDb, isFalse);
    expect(find.text('Menú de desarrollador'), findsOneWidget);
    expect(find.text('Guardar cambios reales en BD'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(vm.persistTestModalsToDb, isTrue);

    expect(find.text('Confirmación · 1 vehículo'), findsOneWidget);
    expect(find.text('Confirmación · Varios vehículos'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Aviso «Sin conexión / cola pendiente»'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.text('Aviso «Sin conexión / cola pendiente»'),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.text('Aviso «Nueva versión disponible»'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Aviso «Nueva versión disponible»'), findsOneWidget);
  });
}
