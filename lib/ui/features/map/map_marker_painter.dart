import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../../core/utils/geo_utils.dart';

/// Renderiza pines circulares PNG con el color e icono de cada vehículo para MapLibre.
class MapMarkerPainter {
  const MapMarkerPainter._();

  static final Map<String, Uint8List> _cache = {};

  static Future<Uint8List> renderVehiclePin({
    required Color color,
    required IconData icon,
    required bool isSelected,
  }) async {
    final key = '${color.toARGB32()}_${icon.codePoint}_$isSelected';
    final cached = _cache[key];
    if (cached != null) return cached;

    final size = isSelected ? 96.0 : 76.0;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final center = Offset(size / 2, size / 2);
    final radius = size * 0.40;

    // Sombra suave para destacar sobre calles claras
    canvas.drawCircle(
      center.translate(0, 2.5),
      radius + 2,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );

    // Borde exterior blanco o oscuro si está seleccionado o el color es claro
    final isLight = GeoUtils.isLightColor(color);
    canvas.drawCircle(
      center,
      radius + (isSelected ? 4.5 : 3.0),
      Paint()
        ..color = (isSelected || isLight)
            ? const Color(0xFF0F172A)
            : Colors.white,
    );

    if (isSelected) {
      canvas.drawCircle(
        center,
        radius + 2.0,
        Paint()..color = Colors.white,
      );
    }

    // Círculo relleno del color del vehículo
    canvas.drawCircle(
      center,
      radius,
      Paint()..color = color,
    );

    // Icono centrado con contraste automático
    final textPainter = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontSize: size * 0.44,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          color: GeoUtils.contrastingIconColor(color),
        ),
      ),
    )..layout();

    textPainter.paint(
      canvas,
      Offset(
        center.dx - textPainter.width / 2,
        center.dy - textPainter.height / 2,
      ),
    );

    final image = await recorder.endRecording().toImage(
      size.toInt(),
      size.toInt(),
    );
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    final bytes = byteData!.buffer.asUint8List();
    _cache[key] = bytes;
    return bytes;
  }
}
