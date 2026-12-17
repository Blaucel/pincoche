import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pincoche/domain/models/parking_location.dart';
import 'package:pincoche/domain/models/vehicle.dart';
import 'package:pincoche/ui/features/map/vehicle_bottom_card.dart';

void main() {
  final sampleVehicle = Vehicle(
    id: 'v1',
    groupId: 'g1',
    name: 'Golf Gris',
    colorHex: '#6B7280',
    iconKey: 'car',
    createdAt: DateTime(2026, 12, 1),
  );

  final sampleParking = ParkingLocation(
    id: 'p1',
    vehicleId: 'v1',
    latitude: 40.4192,
    longitude: -3.6887,
    accuracyM: 6,
    source: ParkingSource.auto,
    parkedAt: DateTime(2026, 12, 12, 19),
  );

  testWidgets(
    'muestra Cómo llegar e icono discreto de guardado manual si ya hay aparcamiento',
    (WidgetTester tester) async {
      var manualTapped = 0;
      var routeTapped = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VehicleBottomCard(
              selected: sampleVehicle,
              latest: sampleParking,
              parkedTimeLabel: 'Hace 5 min',
              distanceMeters: 370,
              isBusy: false,
              isCalculatingRoute: false,
              onFocusVehicle: () {},
              onOpenHistory: () {},
              onManualPark: () => manualTapped++,
              onStartRoute: () => routeTapped++,
            ),
          ),
        ),
      );

      expect(find.text('Cómo llegar'), findsOneWidget);
      expect(find.text('Fijar primera ubicación'), findsNothing);
      expect(find.text('Aparcar aquí'), findsNothing);

      final manualIcon = find.byTooltip('Guardar ubicación manualmente');
      expect(manualIcon, findsOneWidget);
      expect(find.byTooltip('Últimos 5 y logs'), findsOneWidget);

      await tester.tap(manualIcon);
      await tester.pump();
      expect(manualTapped, 1);

      await tester.tap(find.text('Cómo llegar'));
      await tester.pump();
      expect(routeTapped, 1);
    },
  );

  testWidgets(
    'muestra Fijar primera ubicación cuando el coche aún no tiene aparcamiento',
    (WidgetTester tester) async {
      var manualTapped = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VehicleBottomCard(
              selected: sampleVehicle,
              latest: null,
              parkedTimeLabel: null,
              distanceMeters: null,
              isBusy: false,
              isCalculatingRoute: false,
              onFocusVehicle: () {},
              onOpenHistory: () {},
              onManualPark: () => manualTapped++,
              onStartRoute: () {},
            ),
          ),
        ),
      );

      expect(find.text('Fijar primera ubicación'), findsOneWidget);
      expect(find.text('Cómo llegar'), findsNothing);
      expect(find.byTooltip('Guardar ubicación manualmente'), findsNothing);

      await tester.tap(find.text('Fijar primera ubicación'));
      await tester.pump();
      expect(manualTapped, 1);
    },
  );

  testWidgets(
    'muestra estado vacío y botón Añadir vehículo cuando no hay vehículos',
    (WidgetTester tester) async {
      var addTapped = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VehicleBottomCard(
              selected: null,
              latest: null,
              parkedTimeLabel: null,
              distanceMeters: null,
              isBusy: false,
              isCalculatingRoute: false,
              onFocusVehicle: null,
              onOpenHistory: null,
              onManualPark: null,
              onStartRoute: null,
              onAddVehicle: () => addTapped++,
            ),
          ),
        ),
      );

      expect(find.text('Sin vehículos en el grupo'), findsOneWidget);
      expect(find.text('Añadir vehículo'), findsOneWidget);

      await tester.tap(find.text('Añadir vehículo'));
      await tester.pump();
      expect(addTapped, 1);
    },
  );
}
