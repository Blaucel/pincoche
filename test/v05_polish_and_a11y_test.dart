import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pincoche/core/utils/global_error_handler.dart';
import 'package:pincoche/data/repositories/demo_repositories.dart';
import 'package:pincoche/data/services/tracking_storage_service.dart';
import 'package:pincoche/domain/models/parking_detection.dart';
import 'package:pincoche/domain/models/parking_location.dart';
import 'package:pincoche/domain/models/user_avatar.dart';
import 'package:pincoche/domain/models/vehicle.dart';
import 'package:pincoche/ui/core/theme/app_theme.dart';
import 'package:pincoche/ui/core/widgets/privacy_policy_dialog.dart';
import 'package:pincoche/ui/core/widgets/update_available_dialog.dart';
import 'package:pincoche/ui/features/group/group_management_view.dart';
import 'package:pincoche/ui/features/group/group_view_model.dart';
import 'package:pincoche/ui/features/map/parking_disambiguation_sheet.dart';
import 'package:pincoche/ui/features/map/vehicle_bottom_card.dart';
import 'package:pincoche/ui/features/map/widgets/map_top_bar.dart';
import 'package:pincoche/ui/features/map/widgets/offline_queue_banner.dart';
import 'package:pincoche/ui/features/map/widgets/user_account_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('GlobalErrorHandler formatea errores en una línea y ThemeMode persiste', () async {
    SharedPreferences.setMockInitialValues({});
    final formatted = GlobalErrorHandler.formatErrorMessage(
      StateError('fallo\ninesperado'),
      StackTrace.current,
      source: 'Flutter',
    );
    expect(formatted, startsWith('[ERROR GLOBAL][Flutter]'));
    expect(formatted, isNot(contains('\n')));

    final storage = TrackingStorageService();
    expect(await storage.loadThemeMode(), 'system');
    await storage.saveThemeMode('dark');
    expect(await storage.loadThemeMode(), 'dark');
    await storage.saveThemeMode('light');
    expect(await storage.loadThemeMode(), 'light');
  });

  testWidgets('GroupManagementView permite renombrar el grupo y transferir administración', (
    WidgetTester tester,
  ) async {
    final vm = GroupViewModel(groupRepository: DemoGroupRepository());
    await vm.loadAll();
    addTearDown(vm.dispose);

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

    // 1. Renombrar grupo
    await tester.tap(find.byTooltip('Renombrar grupo'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Casa Palma');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(vm.activeGroup?.name, 'Casa Palma');
    expect(find.text('Casa Palma'), findsOneWidget);

    // 2. Transferir administración a Carlos
    final transferBtn = find.byTooltip('Transferir administración').first;
    await tester.scrollUntilVisible(
      transferBtn,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(transferBtn);
    await tester.pumpAndSettle();
    await tester.tap(transferBtn);
    await tester.pumpAndSettle();
    expect(find.text('Transferir administración'), findsOneWidget);
    await tester.tap(find.text('Transferir'));
    await tester.pumpAndSettle();
    expect(vm.activeGroup?.isAdmin, isFalse);
    expect(find.text('Miembro'), findsWidgets);
  });

  testWidgets('UserAccountSheet muestra Eliminar cuenta y datos', (
    WidgetTester tester,
  ) async {
    var deletedClicked = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: UserAccountSheet(
            userDisplayName: 'Emilio',
            activeGroupName: 'Familia',
            isDemoMode: true,
            userAvatar: const UserAvatarPreference(),
            onCustomizeAvatar: () {},
            onOpenGroupManagement: () {},
            onScanQr: () {},
            onSignOut: () {},
            onDeleteAccount: () => deletedClicked = true,
          ),
        ),
      ),
    );
    expect(find.text('Eliminar cuenta y datos'), findsOneWidget);
    await tester.tap(find.text('Eliminar cuenta y datos'));
    expect(deletedClicked, isTrue);
  });

  testWidgets('PrivacyPolicyDialog y UpdateAvailableDialog funcionan en modo oscuro', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: const Scaffold(body: PrivacyPolicyDialog()),
      ),
    );
    expect(find.text('Política de privacidad'), findsOneWidget);
    expect(find.text('Ver completa'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        key: const ValueKey('update_dialog_app'),
        theme: AppTheme.dark(),
        home: const Scaffold(
          body: UpdateAvailableDialog(
            currentVersion: '0.5.0',
            latestVersion: '0.6.0',
            notes: '• Prueba de notas',
            isTest: true,
          ),
        ),
      ),
    );
    expect(find.text('Nueva versión disponible'), findsOneWidget);
    expect(find.text('PRUEBA DE MODAL'), findsOneWidget);
    expect(find.text('Ver descarga'), findsOneWidget);
  });

  testWidgets('Tarjetas principales en modo oscuro y fuente grande (1.6x) no desbordan', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final vehicle = Vehicle(
      id: 'v1',
      groupId: 'g1',
      name: 'Toyota Auris Familiar',
      colorHex: '#111827',
      iconKey: 'suv',
      createdAt: DateTime(2026, 12, 1),
    );
    final parking = ParkingLocation(
      id: 'p1',
      vehicleId: 'v1',
      latitude: 39.53,
      longitude: 2.76,
      accuracyM: 5,
      source: ParkingSource.auto,
      parkedAt: DateTime(2026, 12, 22, 18),
    );
    final pending = PendingParkingConfirmation(
      id: 'pend-1',
      latitude: 39.53,
      longitude: 2.76,
      accuracyM: 5,
      parkedAt: DateTime(2026, 12, 22, 18),
      addressLabel: 'Carrer de Lisboa 14A, Bellavista',
      candidateVehicles: const [
        VehicleSnapshot(
          id: 'v1',
          name: 'Toyota Auris Familiar',
          colorHex: '#111827',
          iconKey: 'suv',
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
          child: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  MapTopBar(
                    vehicles: [vehicle],
                    selectedVehicle: vehicle,
                    isListeningRealGps: true,
                    userAvatar: const UserAvatarPreference(),
                    userDisplayName: 'Emilio',
                    onOpenDrawer: () {},
                    onSelectVehicle: (_) {},
                    onCenterMyLocation: () {},
                    onOpenUserSheet: () {},
                  ),
                  const SizedBox(height: 8),
                  OfflineQueueBanner(
                    pendingCount: 2,
                    isTest: true,
                    onRetry: () {},
                    onDismiss: () {},
                  ),
                  const SizedBox(height: 8),
                  ParkingDisambiguationBanner(
                    confirmation: pending,
                    onSelectVehicle: (_) {},
                    onDismiss: () {},
                    onFocusLocation: () {},
                    onAdjustLocation: () {},
                  ),
                  const SizedBox(height: 8),
                  VehicleBottomCard(
                    selected: vehicle,
                    latest: parking,
                    parkedTimeLabel: 'Hace 5 min',
                    distanceMeters: 240,
                    isBusy: false,
                    isCalculatingRoute: false,
                    onFocusVehicle: () {},
                    onOpenHistory: () {},
                    onManualPark: () {},
                    onStartRoute: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
