import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pincoche/data/services/supabase_service.dart';
import 'package:pincoche/data/services/tracking_storage_service.dart';
import 'package:pincoche/domain/models/parking_detection.dart';
import 'package:pincoche/ui/features/map/parking_disambiguation_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('decideSessionRecoveryAction', () {
    const nowSec = 1700000000;
    const nowMs = nowSec * 1000;

    test('devuelve none cuando no hay tokens en disco', () {
      expect(
        decideSessionRecoveryAction(
          diskAccessToken: null,
          diskRefreshToken: null,
          diskExpiresAtEpochSec: null,
          memoryAccessToken: null,
          memoryExpiresAtEpochSec: null,
          nowEpochSec: nowSec,
          isBackgroundIsolate: false,
          refreshLockMs: 0,
          nowMs: nowMs,
        ),
        SessionRecoveryAction.none,
      );
    });

    test('devuelve useDiskSession si disco es vigente y falta en memoria', () {
      expect(
        decideSessionRecoveryAction(
          diskAccessToken: 'disk-token',
          diskRefreshToken: 'disk-refresh',
          diskExpiresAtEpochSec: nowSec + 1800,
          memoryAccessToken: null,
          memoryExpiresAtEpochSec: null,
          nowEpochSec: nowSec,
          isBackgroundIsolate: true,
          refreshLockMs: 0,
          nowMs: nowMs,
        ),
        SessionRecoveryAction.useDiskSession,
      );
    });

    test('devuelve useDiskSession si disco tiene un token más reciente que memoria', () {
      expect(
        decideSessionRecoveryAction(
          diskAccessToken: 'disk-token-new',
          diskRefreshToken: 'disk-refresh-new',
          diskExpiresAtEpochSec: nowSec + 3600,
          memoryAccessToken: 'mem-token-old',
          memoryExpiresAtEpochSec: nowSec + 300,
          nowEpochSec: nowSec,
          isBackgroundIsolate: false,
          refreshLockMs: 0,
          nowMs: nowMs,
        ),
        SessionRecoveryAction.useDiskSession,
      );
    });

    test('devuelve none si el token en memoria ya es vigente y coincide con disco', () {
      expect(
        decideSessionRecoveryAction(
          diskAccessToken: 'same-token',
          diskRefreshToken: 'refresh-1',
          diskExpiresAtEpochSec: nowSec + 1800,
          memoryAccessToken: 'same-token',
          memoryExpiresAtEpochSec: nowSec + 1800,
          nowEpochSec: nowSec,
          isBackgroundIsolate: true,
          refreshLockMs: 0,
          nowMs: nowMs,
        ),
        SessionRecoveryAction.none,
      );
    });

    test('devuelve refreshWithToken cuando el access_token expiró o está a <=120s de expirar', () {
      expect(
        decideSessionRecoveryAction(
          diskAccessToken: 'expired-token',
          diskRefreshToken: 'valid-refresh',
          diskExpiresAtEpochSec: nowSec - 60,
          memoryAccessToken: null,
          memoryExpiresAtEpochSec: null,
          nowEpochSec: nowSec,
          isBackgroundIsolate: true,
          refreshLockMs: nowMs - 20000,
          nowMs: nowMs,
        ),
        SessionRecoveryAction.refreshWithToken,
      );

      expect(
        decideSessionRecoveryAction(
          diskAccessToken: 'soon-expiring',
          diskRefreshToken: 'valid-refresh',
          diskExpiresAtEpochSec: nowSec + 90,
          memoryAccessToken: 'soon-expiring',
          memoryExpiresAtEpochSec: nowSec + 90,
          nowEpochSec: nowSec,
          isBackgroundIsolate: false,
          refreshLockMs: nowMs - 1000,
          nowMs: nowMs,
        ),
        SessionRecoveryAction.refreshWithToken,
      );
    });

    test('devuelve waitForOtherIsolate en segundo plano si el lock es reciente (<15s)', () {
      expect(
        decideSessionRecoveryAction(
          diskAccessToken: 'expired-token',
          diskRefreshToken: 'valid-refresh',
          diskExpiresAtEpochSec: nowSec - 10,
          memoryAccessToken: null,
          memoryExpiresAtEpochSec: null,
          nowEpochSec: nowSec,
          isBackgroundIsolate: true,
          refreshLockMs: nowMs - 5000,
          nowMs: nowMs,
        ),
        SessionRecoveryAction.waitForOtherIsolate,
      );
    });

    test('devuelve none si expiró y no existe refresh_token', () {
      expect(
        decideSessionRecoveryAction(
          diskAccessToken: 'expired-token',
          diskRefreshToken: '',
          diskExpiresAtEpochSec: nowSec - 10,
          memoryAccessToken: null,
          memoryExpiresAtEpochSec: null,
          nowEpochSec: nowSec,
          isBackgroundIsolate: true,
          refreshLockMs: 0,
          nowMs: nowMs,
        ),
        SessionRecoveryAction.none,
      );
    });
  });

  test('TrackingStorageService guarda y lee la última versión ejecutada', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = TrackingStorageService();
    expect(await storage.loadLastAppVersion(), isNull);
    await storage.saveLastAppVersion('0.5.1+6');
    expect(await storage.loadLastAppVersion(), '0.5.1+6');
  });

  testWidgets('Banner de confirmación de 3 vehículos con scroll no desborda en pantalla compacta', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(360, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final conf = PendingParkingConfirmation(
      id: 'conf-3-compact',
      latitude: 39.5696,
      longitude: 2.6502,
      accuracyM: 6.0,
      parkedAt: DateTime.utc(2026, 12, 24, 12, 0),
      candidateVehicles: const [
        VehicleSnapshot(
          id: 'v1',
          name: 'Toyota Auris',
          colorHex: '#6B7280',
          iconKey: 'car',
        ),
        VehicleSnapshot(
          id: 'v2',
          name: 'Polo Blanco',
          colorHex: '#FFFFFF',
          iconKey: 'suv',
        ),
        VehicleSnapshot(
          id: 'v3',
          name: 'Moto Naranja',
          colorHex: '#EA580C',
          iconKey: 'moto',
        ),
      ],
      addressLabel: 'Carrer de Lisboa 14, Bellavista',
      locationNote: 'Última señal GPS antes de entrar en garaje/interior',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 600 * 0.56),
              child: SingleChildScrollView(
                child: ParkingDisambiguationBanner(
                  confirmation: conf,
                  onSelectVehicle: (_) {},
                  onDismiss: () {},
                  onFocusLocation: () {},
                  onAdjustLocation: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Toyota Auris'), findsOneWidget);
    expect(find.text('Moto Naranja'), findsOneWidget);
  });
}
