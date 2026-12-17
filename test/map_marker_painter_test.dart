import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pincoche/core/utils/geo_utils.dart';
import 'package:pincoche/ui/features/map/map_marker_painter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('popularVehicleColors follows popularity order and contrasts cleanly', () {
    expect(GeoUtils.popularVehicleColors.length, 11);
    expect(
      GeoUtils.popularVehicleColors.take(4).map((c) => c.name),
      equals(['Blanco', 'Negro', 'Plata', 'Gris']),
    );
    expect(
      GeoUtils.contrastingIconColor(Colors.white),
      const Color(0xFF0F172A),
    );
    expect(
      GeoUtils.contrastingIconColor(const Color(0xFF111827)),
      Colors.white,
    );
    expect(GeoUtils.colorToHex(const Color(0xFF16A34A)), '#16A34A');
  });

  test('MapMarkerPainter renders valid PNG bytes for dark, white and custom 2-layer pins', () async {
    final darkBytes = await MapMarkerPainter.renderVehiclePin(
      color: const Color(0xFF0D9488),
      iconKey: 'car',
      isSelected: true,
    );
    final whiteBytes = await MapMarkerPainter.renderVehiclePin(
      color: Colors.white,
      iconKey: 'moto',
      isSelected: false,
    );
    final kickBytes = await MapMarkerPainter.renderVehiclePin(
      color: const Color(0xFF2563EB),
      iconKey: 'kickscooter',
      isSelected: false,
    );

    expect(darkBytes.length, greaterThan(100));
    expect(darkBytes.sublist(0, 4), equals([137, 80, 78, 71]));
    expect(whiteBytes.length, greaterThan(100));
    expect(whiteBytes.sublist(0, 4), equals([137, 80, 78, 71]));
    expect(kickBytes.length, greaterThan(100));
    expect(kickBytes.sublist(0, 4), equals([137, 80, 78, 71]));
  });
}
