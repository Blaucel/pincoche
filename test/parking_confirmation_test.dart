import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pincoche/data/services/notification_service.dart';
import 'package:pincoche/data/services/tracking_storage_service.dart';
import 'package:pincoche/domain/models/parking_detection.dart';
import 'package:pincoche/ui/features/map/parking_disambiguation_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

PendingParkingConfirmation _makeConfirmation(
  int count, {
  String? addressLabel,
  String? locationNote,
}) {
  final all = const [
    VehicleSnapshot(
      id: 'car-1',
      name: 'Golf Gris',
      colorHex: '#6B7280',
      iconKey: 'car',
      lastLatitude: 40.4168,
      lastLongitude: -3.7038,
    ),
    VehicleSnapshot(
      id: 'car-2',
      name: 'Polo Blanco',
      colorHex: '#FFFFFF',
      iconKey: 'electric',
      lastLatitude: 40.41685,
      lastLongitude: -3.70382,
    ),
    VehicleSnapshot(
      id: 'car-3',
      name: 'Moto Naranja',
      colorHex: '#EA580C',
      iconKey: 'moto',
      lastLatitude: 40.41682,
      lastLongitude: -3.70379,
    ),
  ];
  return PendingParkingConfirmation(
    id: 'conf-$count',
    latitude: 40.431,
    longitude: -3.711,
    accuracyM: 6.0,
    parkedAt: DateTime.utc(2026, 12, 13, 12, 0),
    candidateVehicles: all.take(count).toList(),
    addressLabel: addressLabel,
    locationNote: locationNote,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('buildParkingPromptCopy y buildParkingPromptActions cubren 1, 2 y 3 coches con descarte', () {
    // 1 coche: pregunta confirmación directa + "No he cogido ningún vehículo"
    final single = _makeConfirmation(
      1,
      addressLabel: 'Calle de Alcalá 42, Salamanca',
      locationNote: 'Desconexión Bluetooth de SEAT_BT',
    );
    final singleCopy = buildParkingPromptCopy(single);
    final singleActions = buildParkingPromptActions(single);
    expect(singleCopy.title, 'Se va a establecer un nuevo aparcamiento');
    expect(singleCopy.body, contains('A las ${single.formattedTimeLabel}'));
    expect(singleCopy.body, contains('Golf Gris'));
    expect(singleCopy.body, contains('Calle de Alcalá 42, Salamanca'));
    expect(singleCopy.body, contains('Desconexión Bluetooth de SEAT_BT'));
    expect(singleCopy.body, contains('bus'));
    expect(singleActions.length, 2);
    expect(singleActions[0].id, '${kVehicleActionPrefix}car-1');
    expect(singleActions[0].title, 'Sí, Golf Gris');
    expect(singleActions[1].id, kNoVehicleActionId);
    expect(singleActions[1].title, 'No he cogido ningún vehículo');

    // 2 coches: 2 botones de coche + "No cogí ninguno" (límite Android = 3 acciones)
    final two = _makeConfirmation(2);
    final twoCopy = buildParkingPromptCopy(two);
    final twoActions = buildParkingPromptActions(two);
    expect(twoCopy.title, '¿Qué vehículo acabas de aparcar?');
    expect(twoCopy.body, contains('Golf Gris, Polo Blanco'));
    expect(twoActions.length, 3);
    expect(twoActions[0].id, '${kVehicleActionPrefix}car-1');
    expect(twoActions[1].id, '${kVehicleActionPrefix}car-2');
    expect(twoActions[2].id, kNoVehicleActionId);
    expect(twoActions[2].title, 'No cogí ninguno');

    // 3 coches: máximo 3 acciones en notificación + cuerpo indica abrir aviso para ver todos
    final three = _makeConfirmation(3);
    final threeCopy = buildParkingPromptCopy(three);
    final threeActions = buildParkingPromptActions(three);
    expect(threeCopy.title, '¿Qué vehículo acabas de aparcar?');
    expect(threeCopy.body, contains('Moto Naranja'));
    expect(threeActions.length, 3);
    expect(threeActions.last.id, kNoVehicleActionId);
  });

  test('NotificationService.handleActionResponse con kNoVehicleActionId limpia sin guardar aparcamiento', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = TrackingStorageService();
    await storage.savePendingConfirmation(_makeConfirmation(2));

    var dismissedEventFired = false;
    final sub = NotificationService.onParkingDismissed.listen((_) {
      dismissedEventFired = true;
    });
    addTearDown(sub.cancel);

    await NotificationService.handleActionResponse(
      const NotificationResponse(
        notificationResponseType: NotificationResponseType.selectedNotificationAction,
        actionId: kNoVehicleActionId,
      ),
    );

    expect(await storage.loadPendingConfirmation(), isNull);
    expect(await storage.loadPendingUploads(), isEmpty);
    expect(dismissedEventFired, isTrue);
    final logs = await storage.loadDebugLogs();
    expect(logs.first, contains('no se ha cogido ningún vehículo'));
  });

  testWidgets('ParkingDisambiguationBanner prioriza Confirmar a ancho completo con color de marca y soporta Centrar/Ajustar punto', (
    WidgetTester tester,
  ) async {
    var selectedId = '';
    var dismissed = false;
    var focused = false;
    var adjusted = false;

    // Coche negro (#111827): el botón principal debe seguir usando colorScheme.primary, nunca negro.
    final singleBanner = PendingParkingConfirmation(
      id: 'conf-black',
      latitude: 40.431,
      longitude: -3.711,
      accuracyM: 6.0,
      parkedAt: DateTime.utc(2026, 12, 13, 12, 0),
      candidateVehicles: const [
        VehicleSnapshot(
          id: 'car-black',
          name: 'Golf Negro',
          colorHex: '#111827',
          iconKey: 'car',
        ),
      ],
      addressLabel: 'Calle de Alcalá 42, Salamanca',
      locationNote: 'Última señal GPS antes de entrar en garaje/interior',
      isTest: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0F766E)),
        ),
        home: Scaffold(
          body: ParkingDisambiguationBanner(
            confirmation: singleBanner,
            onSelectVehicle: (id) => selectedId = id,
            onDismiss: () => dismissed = true,
            onFocusLocation: () => focused = true,
            onAdjustLocation: () => adjusted = true,
          ),
        ),
      ),
    );

    expect(find.text('PRUEBA DE MODAL'), findsOneWidget);
    expect(find.text('Se va a establecer un nuevo aparcamiento'), findsOneWidget);
    expect(
      find.text(
        'A las ${singleBanner.formattedTimeLabel} · Cerca de Calle de Alcalá 42, Salamanca',
      ),
      findsOneWidget,
    );
    expect(
      find.text('Última señal GPS antes de entrar en garaje/interior'),
      findsOneWidget,
    );
    expect(find.text('Confirmar: Golf Negro'), findsOneWidget);
    expect(find.text('No he cogido ningún vehículo'), findsOneWidget);

    final confirmFinder = find.byKey(const Key('confirm_vehicle_button_car-black'));
    final dismissFinder = find.byKey(const Key('dismiss_pending_parking_button'));
    final confirmSize = tester.getSize(confirmFinder);
    final dismissSize = tester.getSize(dismissFinder);
    expect(confirmSize.width, greaterThan(dismissSize.width));
    expect(confirmSize.height, greaterThanOrEqualTo(dismissSize.height));

    await tester.tap(find.text('Centrar'));
    await tester.tap(find.text('Ajustar punto'));
    expect(focused, isTrue);
    expect(adjusted, isTrue);

    await tester.tap(dismissFinder);
    expect(dismissed, isTrue);
    expect(selectedId, isEmpty);

    // Caso 3 coches en misma zona: muestra todos los candidatos en columna + botón de descarte
    dismissed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ParkingDisambiguationBanner(
            confirmation: _makeConfirmation(3),
            onSelectVehicle: (id) => selectedId = id,
            onDismiss: () => dismissed = true,
          ),
        ),
      ),
    );

    expect(find.text('¿Qué vehículo acabas de aparcar?'), findsOneWidget);
    expect(find.text('Golf Gris'), findsOneWidget);
    expect(find.text('Polo Blanco'), findsOneWidget);
    expect(find.text('Moto Naranja'), findsOneWidget);
    expect(find.text('No he cogido ningún vehículo'), findsOneWidget);

    await tester.tap(find.text('Moto Naranja'));
    expect(selectedId, 'car-3');
    expect(dismissed, isFalse);
  });
}
