import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide ErrorFormatter;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pincoche/core/utils/error_formatter.dart';
import 'package:pincoche/core/utils/geo_utils.dart';
import 'package:pincoche/data/repositories/auth_repository.dart';
import 'package:pincoche/data/repositories/demo_repositories.dart';
import 'package:pincoche/data/repositories/group_repository.dart';
import 'package:pincoche/data/services/auth_service.dart';
import 'package:pincoche/data/services/tracking_storage_service.dart';
import 'package:pincoche/data/services/walking_route_service.dart';
import 'package:pincoche/domain/models/family_group.dart';
import 'package:pincoche/domain/models/parking_detection.dart';
import 'package:pincoche/domain/models/walking_route.dart';
import 'package:pincoche/features/tracking/background_tracking_service.dart';
import 'package:pincoche/ui/features/auth/auth_view_model.dart';
import 'package:pincoche/ui/features/group/group_management_view.dart';
import 'package:pincoche/ui/features/group/group_onboarding_view.dart';
import 'package:pincoche/ui/features/group/group_view_model.dart';
import 'package:pincoche/ui/features/map/map_view_model.dart';
import 'package:pincoche/ui/features/map/widgets/map_drawer.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _RecordingTrackingService extends BackgroundTrackingService {
  _RecordingTrackingService({required super.storage});

  bool stoppedCalled = false;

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
  Future<void> stop() async {
    stoppedCalled = true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ErrorFormatter sanitiza errores técnicos y preserva mensajes de negocio', () {
    const pgRls = PostgrestException(
      message: 'new row violates row-level security policy for table "vehicles"',
      code: '42501',
    );
    final rlsMsg = ErrorFormatter.friendlyMessage(pgRls);
    expect(rlsMsg, 'No tienes permisos para realizar esta acción.');
    expect(rlsMsg.toLowerCase(), isNot(contains('row-level')));
    expect(rlsMsg.toLowerCase(), isNot(contains('vehicles')));

    const pgCheck = PostgrestException(
      message: 'violates check constraint "vehicles_name_check"',
      code: '23514',
    );
    final checkMsg = ErrorFormatter.friendlyMessage(pgCheck);
    expect(checkMsg, 'Alguno de los datos introducidos no es válido.');
    expect(checkMsg, isNot(contains('vehicles_name_check')));

    const pgBusiness = PostgrestException(
      message: 'Invitación no válida',
      code: 'P0001',
    );
    expect(ErrorFormatter.friendlyMessage(pgBusiness), 'Invitación no válida.');

    const authExpired = AuthException('Invalid Refresh Token: Already Used');
    expect(
      ErrorFormatter.friendlyMessage(authExpired),
      'Tu sesión ha caducado. Vuelve a iniciar sesión.',
    );

    expect(
      ErrorFormatter.friendlyMessage(TimeoutException('timed out')),
      contains('Sin conexión a internet'),
    );
    expect(
      ErrorFormatter.friendlyMessage(http.ClientException('Failed host lookup')),
      contains('Sin conexión a internet'),
    );

    final rawSqlLeak = Exception(
      'SELECT * FROM parking_locations WHERE secret_column = 123',
    );
    final sanitized = ErrorFormatter.friendlyMessage(rawSqlLeak);
    expect(sanitized, isNot(contains('SELECT')));
    expect(sanitized, isNot(contains('parking_locations')));
  });

  test('TrackingStorageService.clearUserData elimina todas las claves locales', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = TrackingStorageService();

    await storage.setPaused(true);
    await storage.setDisclosureAccepted(true);
    await storage.setSelectedVehicleId('car-1');
    await storage.saveVehicleSnapshots([
      const VehicleSnapshot(
        id: 'car-1',
        name: 'Golf Gris',
        colorHex: '#6B7280',
        lastLatitude: 40.42,
        lastLongitude: -3.69,
      ),
    ]);
    await storage.saveDetectorState({'state': 'driving'});
    await storage.savePendingConfirmation(
      PendingParkingConfirmation(
        id: 'conf-1',
        latitude: 40.42,
        longitude: -3.69,
        accuracyM: 5,
        parkedAt: DateTime.utc(2026, 12, 13),
        candidateVehicles: const [],
      ),
    );
    await storage.enqueuePendingUpload(
      PendingParkingUpload(
        id: 'up-1',
        vehicleId: 'car-1',
        vehicleName: 'Golf Gris',
        latitude: 40.42,
        longitude: -3.69,
        parkedAt: DateTime.utc(2026, 12, 13),
      ),
    );
    await storage.appendDebugLog('Registro confidencial');

    await storage.clearUserData();

    expect(await storage.isPaused(), isFalse);
    expect(await storage.isDisclosureAccepted(), isFalse);
    expect(await storage.getSelectedVehicleId(), isNull);
    expect(await storage.loadVehicleSnapshots(), isEmpty);
    expect(await storage.loadDetectorState(), isNull);
    expect(await storage.loadPendingConfirmation(), isNull);
    expect(await storage.loadPendingUploads(), isEmpty);
    expect(await storage.loadDebugLogs(), isEmpty);
  });

  test('MapViewModel y GroupViewModel limpian toda la sesión y detienen GPS al cerrar sesión', () async {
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
    final tracking = _RecordingTrackingService(storage: storage);
    final groupVm = GroupViewModel(groupRepository: DemoGroupRepository());
    final mapVm = MapViewModel(
      parkingRepository: DemoParkingRepository(),
      storage: storage,
      trackingService: tracking,
      isDemoMode: true,
    );
    addTearDown(() {
      groupVm.dispose();
      mapVm.dispose();
    });

    await groupVm.loadAll();
    expect(groupVm.groups, isNotEmpty);
    expect(groupVm.vehicles, isNotEmpty);

    await mapVm.initialize(groupVm.vehicles);
    await mapVm.triggerDemoMultiVehiclePrompt();
    expect(mapVm.vehicles, isNotEmpty);
    expect(mapVm.selectedVehicle, isNotNull);
    expect(mapVm.pendingConfirmation, isNotNull);

    groupVm.clearSession();
    await mapVm.clearSession();

    expect(groupVm.groups, isEmpty);
    expect(groupVm.activeGroup, isNull);
    expect(groupVm.vehicles, isEmpty);
    expect(groupVm.members, isEmpty);
    expect(groupVm.hasLoadedOnce, isFalse);

    expect(tracking.stoppedCalled, isTrue);
    expect(mapVm.vehicles, isEmpty);
    expect(mapVm.selectedVehicle, isNull);
    expect(mapVm.parkingsByVehicle, isEmpty);
    expect(mapVm.pendingConfirmation, isNull);
    expect(mapVm.activeRoute, isNull);
    expect(mapVm.debugLogs, isEmpty);
    expect(await storage.loadPendingConfirmation(), isNull);
    expect(await storage.loadVehicleSnapshots(), isEmpty);
  });

  test('GroupInvite.parseTokenFromQr rechaza esquemas y cargas maliciosas', () {
    final validHex = 'a1b2c3d4' * 6; // 48 chars
    expect(
      GroupInvite.parseTokenFromQr('pincoche://invite?token=$validHex'),
      validHex,
    );
    expect(GroupInvite.parseTokenFromQr(validHex), validHex);

    expect(GroupInvite.parseTokenFromQr(''), isNull);
    expect(GroupInvite.parseTokenFromQr('https://evil.example/?token=$validHex'), isNull);
    expect(GroupInvite.parseTokenFromQr('javascript:alert(1)'), isNull);
    expect(GroupInvite.parseTokenFromQr('ymicoche://invite?token=$validHex'), isNull);
    expect(GroupInvite.parseTokenFromQr('abc'), isNull);
    expect(GroupInvite.parseTokenFromQr("'; DROP TABLE vehicles;--"), isNull);
  });

  test('WalkingRouteService rechaza coordenadas NaN o fuera de rango sin llamar a red', () async {
    var networkCalled = false;
    final service = WalkingRouteService(
      client: MockClient((_) async {
        networkCalled = true;
        return http.Response('{}', 200);
      }),
    );

    final invalidRoute = await service.fetchWalkingRoute(
      vehicleId: 'v1',
      vehicleName: 'Golf Gris',
      origin: const RoutePoint(latitude: double.nan, longitude: -3.69),
      destination: const RoutePoint(latitude: 120.0, longitude: -3.68),
    );

    expect(networkCalled, isFalse);
    expect(invalidRoute.isFallbackStraightLine, isTrue);
    expect(invalidRoute.origin.latitude.isFinite, isTrue);
    expect(invalidRoute.destination.latitude.isFinite, isTrue);
  });

  testWidgets('GroupManagementView exige confirmación antes de borrar vehículo o quitar miembro', (
    WidgetTester tester,
  ) async {
    final vm = GroupViewModel(groupRepository: DemoGroupRepository());
    await vm.loadAll();
    addTearDown(vm.dispose);

    final initialVehicleCount = vm.vehicles.length;
    final initialMemberCount = vm.members.length;
    expect(initialVehicleCount, greaterThan(1));
    expect(initialMemberCount, greaterThan(1));

    await tester.pumpWidget(
      MaterialApp(
        home: GroupManagementView(
          viewModel: vm,
          currentUserId: DemoGroupRepository.demoUserId,
          onSignOut: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Cancelar eliminación de vehículo mantiene la lista intacta
    await tester.tap(find.byTooltip('Eliminar vehículo').first);
    await tester.pumpAndSettle();
    expect(find.text('Eliminar vehículo'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(vm.vehicles.length, initialVehicleCount);

    // 2. Confirmar eliminación de vehículo sí lo elimina
    await tester.tap(find.byTooltip('Eliminar vehículo').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar'));
    await tester.pumpAndSettle();
    expect(vm.vehicles.length, initialVehicleCount - 1);

    // 3. Cancelar expulsión de miembro mantiene los miembros intactos
    final removeBtn = find.byTooltip('Quitar miembro').first;
    await tester.scrollUntilVisible(
      removeBtn,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(removeBtn);
    await tester.pumpAndSettle();
    await tester.tap(removeBtn);
    await tester.pumpAndSettle();
    expect(find.text('Quitar miembro'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(vm.members.length, initialMemberCount);

    // 4. Confirmar expulsión de miembro sí lo elimina
    await tester.ensureVisible(removeBtn);
    await tester.pumpAndSettle();
    await tester.tap(removeBtn);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quitar'));
    await tester.pumpAndSettle();
    expect(vm.members.length, initialMemberCount - 1);
  });

  testWidgets('MapDrawer oculta Menú de desarrollador cuando showDeveloperMenuOption es false y muestra Estado de permisos', (
    WidgetTester tester,
  ) async {
    Widget buildDrawer(bool showOption) {
      return MaterialApp(
        home: Scaffold(
          body: MapDrawer(
            activeGroupName: 'Familia',
            selectedVehicle: null,
            showHistoryPins: true,
            isPaused: false,
            isListeningRealGps: false,
            showDeveloperMenuOption: showOption,
            missingPermissionsCount: 2,
            appVersion: '0.4.0',
            onToggleHistoryPins: () {},
            onOpenHistory: () {},
            onRefreshParkings: () {},
            onTogglePrivacyPause: () {},
            onRequestOrEnableGps: () {},
            onOpenPermissionsStatus: () {},
            onOpenDeveloperMenu: () {},
            onOpenGroupManagement: () {},
            onScanQr: () {},
          ),
        ),
      );
    }

    await tester.pumpWidget(buildDrawer(false));
    expect(find.text('Panel de pruebas GPS'), findsNothing);
    expect(find.text('Menú de desarrollador'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Estado de permisos y GPS'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Estado de permisos y GPS'), findsOneWidget);
    expect(find.text('2 ajuste(s) pendiente(s)'), findsOneWidget);

    await tester.pumpWidget(buildDrawer(true));
    await tester.scrollUntilVisible(
      find.text('Menú de desarrollador'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Menú de desarrollador'), findsOneWidget);
  });

  testWidgets('GroupOnboardingView aplica límites de longitud de BD (80 y 60)', (
    WidgetTester tester,
  ) async {
    final vm = GroupViewModel(groupRepository: DemoGroupRepository());
    addTearDown(vm.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: GroupOnboardingView(
          viewModel: vm,
          onSignOut: () {},
        ),
      ),
    );

    final fields = tester.widgetList<TextField>(find.byType(TextField)).toList();
    expect(fields.length, 2);
    expect(fields[0].maxLength, 80);
    expect(fields[1].maxLength, 60);
  });

  test('Contratos de seguridad en SQL, AndroidManifest y AuthViewModel', () {
    // 1. AuthViewModel enterDemoMode solo permitido en debug o DEMO_MODE=true
    final authVm = AuthViewModel(
      authRepository: AuthRepository(authService: AuthService()),
    );
    addTearDown(authVm.dispose);
    authVm.enterDemoMode(); // En flutter test kDebugMode es true.
    expect(authVm.isDemoMode, isTrue);
    expect(authVm.usesDirectWebGoogleButton, isFalse);

    // 2. Contratos de Supabase SQL (esquema completo + migraciones)
    final schemaSql = File('supabase/schema.sql').readAsStringSync();
    final migrationSql =
        File('supabase/migrations/001_security_hardening.sql').readAsStringSync();
    final fixInviteSql =
        File('supabase/migrations/002_fix_create_group_invite.sql').readAsStringSync();
    final cotravelSql =
        File('supabase/migrations/003_deduplicate_cotravel_parking.sql').readAsStringSync();
    final cotravelExpandedSql =
        File('supabase/migrations/004_expand_cotravel_dedup_window.sql').readAsStringSync();
    final alphaLogsIconsSql =
        File('supabase/migrations/005_alpha_logs_and_vehicle_icons.sql').readAsStringSync();
    final unlimitedLogsSql =
        File('supabase/migrations/006_unlimited_alpha_logs.sql').readAsStringSync();
    final accountAdminSql =
        File('supabase/migrations/007_account_deletion_and_group_admin.sql').readAsStringSync();

    for (final sql in [schemaSql, migrationSql]) {
      expect(sql, contains('revoke all on all tables in schema public from anon;'));
      expect(sql, contains('for select to authenticated'));
      expect(sql, contains('prevent_vehicle_group_change'));
      expect(sql, contains('prevent_last_admin_removal'));
      expect(sql, contains('validate_parking_location_before_insert'));
    }
    for (final sql in [schemaSql, alphaLogsIconsSql]) {
      expect(sql, contains('device_debug_logs'));
      expect(sql, contains('using (user_id = auth.uid())'));
      for (final iconKey in GeoUtils.vehicleIconKeys) {
        expect(sql, contains("'$iconKey'"));
      }
    }
    expect(unlimitedLogsSql, contains('drop constraint if exists device_debug_logs_logs_text_check'));
    expect(schemaSql, isNot(contains('<= 120000')));
    for (final sql in [schemaSql, accountAdminSql]) {
      expect(sql, contains('delete_my_account'));
      expect(sql, contains('transfer_group_admin'));
      expect(sql, contains('revoke all on function public.delete_my_account() from public, anon;'));
      expect(sql, contains('revoke all on function public.transfer_group_admin(uuid, uuid) from public, anon;'));
    }
    expect(File('LICENSE').existsSync(), isTrue);
    expect(File('PRIVACY.md').existsSync(), isTrue);
    expect(File('TODO.md').existsSync(), isTrue);
    for (final sql in [schemaSql, cotravelSql, cotravelExpandedSql]) {
      expect(sql, contains('deduplicate_recent_parking_before_insert'));
      expect(sql, contains('trg_zz_deduplicate_recent_parking'));
    }
    expect(schemaSql, contains('<= 600'));
    expect(cotravelExpandedSql, contains('<= 600'));
    for (final sql in [schemaSql, migrationSql, fixInviteSql]) {
      expect(sql, contains('gi.expires_at < now()'));
    }

    // 3. Contratos en AndroidManifest y Web GIS
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android:allowBackup="false"'));
    expect(manifest, contains('android:usesCleartextTraffic="false"'));
    expect(manifest, contains('android:name=".PincocheApplication"'));
    expect(manifest, contains('android:stopWithTask="false"'));
    expect(manifest, contains('android.permission.BLUETOOTH_CONNECT'));
    expect(manifest, contains('android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS'));

    final indexHtml = File('web/index.html').readAsStringSync();
    expect(
      indexHtml,
      contains('<meta name="referrer" content="strict-origin-when-cross-origin">'),
    );
    final googleWebExport =
        File('lib/ui/features/auth/google_web_button.dart').readAsStringSync();
    expect(googleWebExport, contains('if (dart.library.js_interop)'));
  });

  test('GroupRepository.mergeMembersWithProfiles combina perfiles y aplica fallback Familiar', () {
    final members = GroupRepository.mergeMembersWithProfiles(
      const [
        {
          'user_id': 'u-admin',
          'role': 'admin',
          'joined_at': '2026-12-10T10:00:00Z',
        },
        {
          'user_id': 'u-no-profile',
          'role': 'member',
          'joined_at': '2026-12-11T12:00:00Z',
        },
      ],
      const [
        {
          'id': 'u-admin',
          'display_name': 'Elena',
          'avatar_url': 'https://example.com/elena.png',
        },
      ],
    );

    expect(members.length, 2);
    expect(members[0].userId, 'u-admin');
    expect(members[0].displayName, 'Elena');
    expect(members[0].avatarUrl, 'https://example.com/elena.png');
    expect(members[0].role, GroupRole.admin);

    expect(members[1].userId, 'u-no-profile');
    expect(members[1].displayName, 'Familiar');
    expect(members[1].avatarUrl, isNull);
    expect(members[1].role, GroupRole.member);
  });
}
