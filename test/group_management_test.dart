import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pincoche/data/repositories/demo_repositories.dart';
import 'package:pincoche/ui/features/group/group_management_view.dart';
import 'package:pincoche/ui/features/group/group_view_model.dart';

void main() {
  testWidgets('añadir vehículo con color popular y personalizado funciona', (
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

    expect(find.text('Golf Gris'), findsOneWidget);

    await tester.tap(find.text('Añadir'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Moto Blanca');
    await tester.tap(find.byTooltip('Blanco'));
    await tester.tap(find.byIcon(Icons.two_wheeler_rounded));
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    expect(find.text('Moto Blanca'), findsOneWidget);
    expect(find.byIcon(Icons.two_wheeler_rounded), findsOneWidget);

    // Verifica que también abre y aplica el selector de color personalizado sin HEX
    await tester.tap(find.text('Añadir'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Coche Custom');
    await tester.tap(find.byTooltip('Blanco'));
    await tester.tap(find.byTooltip('Personalizado'));
    await tester.pumpAndSettle();

    expect(find.text('Color personalizado'), findsOneWidget);
    expect(find.text('Código Hex (#RRGGBB)'), findsNothing);
    expect(find.byKey(const Key('custom_color_hue_slider')), findsOneWidget);
    expect(
      find.byKey(const Key('custom_color_saturation_slider')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('custom_color_lightness_slider')),
      findsOneWidget,
    );

    await tester.drag(
      find.byKey(const Key('custom_color_hue_slider')),
      const Offset(80, 0),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aplicar'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    expect(find.text('Coche Custom'), findsOneWidget);
    expect(vm.vehicles.last.name, 'Coche Custom');
    expect(vm.vehicles.last.colorHex, isNot('#FFFFFF'));
  });
}
