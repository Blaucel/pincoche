import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/geo_utils.dart';

/// Renderiza pines circulares PNG con carrocería coloreable de 2 capas para MapLibre.
class MapMarkerPainter {
  const MapMarkerPainter._();

  static final Map<String, Uint8List> _cache = {};
  static final Map<String, ui.Image> _assetImageCache = {};

  static Future<ui.Image?> _loadAssetImage(String assetPath) async {
    final cached = _assetImageCache[assetPath];
    if (cached != null) return cached;
    try {
      final data = await rootBundle.load(assetPath);
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      final frame = await codec.getNextFrame();
      _assetImageCache[assetPath] = frame.image;
      return frame.image;
    } catch (_) {
      return null;
    }
  }

  static Future<Uint8List> renderVehiclePin({
    required Color color,
    String iconKey = 'car',
    IconData? icon,
    required bool isSelected,
  }) async {
    final resolvedKey = GeoUtils.resolveVehicleIconKey(iconKey);
    final effectiveFallback = icon ?? GeoUtils.vehicleIconData(iconKey);
    final key =
        '${color.toARGB32()}_${resolvedKey}_${effectiveFallback.codePoint}_$isSelected';
    final cached = _cache[key];
    if (cached != null) return cached;

    final bodyImg = await _loadAssetImage(GeoUtils.vehicleBodyAsset(iconKey));
    final detailsImg =
        await _loadAssetImage(GeoUtils.vehicleDetailsAsset(iconKey));

    final size = isSelected ? 104.0 : 82.0;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final center = Offset(size / 2, size / 2);
    final radius = size * 0.40;
    final isLight = GeoUtils.isLightColor(color);

    // Sombra suave para destacar sobre calles claras
    canvas.drawCircle(
      center.translate(0, 2.5),
      radius + 2.5,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );

    if (bodyImg != null) {
      // Aro exterior del color del coche (o oscuro si seleccionado/color muy claro)
      canvas.drawCircle(
        center,
        radius + (isSelected ? 4.5 : 3.0),
        Paint()
          ..color = (isSelected || isLight)
              ? const Color(0xFF0F172A)
              : color,
      );
      if (isSelected) {
        canvas.drawCircle(
          center,
          radius + 2.0,
          Paint()..color = Colors.white,
        );
      }

      // Fondo neutro claro para que la carrocería coloreada destaque siempre
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = isLight ? const Color(0xFFE2E8F0) : const Color(0xFFF8FAFC),
      );

      final iconSize = radius * 1.62;
      final dst = Rect.fromCenter(
        center: center,
        width: iconSize,
        height: iconSize,
      );
      final src = Rect.fromLTWH(
        0,
        0,
        bodyImg.width.toDouble(),
        bodyImg.height.toDouble(),
      );

      canvas.drawImageRect(
        bodyImg,
        src,
        dst,
        Paint()
          ..filterQuality = FilterQuality.high
          ..colorFilter = ColorFilter.mode(color, BlendMode.srcIn),
      );
      if (detailsImg != null) {
        canvas.drawImageRect(
          detailsImg,
          Rect.fromLTWH(
            0,
            0,
            detailsImg.width.toDouble(),
            detailsImg.height.toDouble(),
          ),
          dst,
          Paint()..filterQuality = FilterQuality.high,
        );
      }
    } else {
      // Fallback vectorial si un entorno de test no carga assets PNG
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
      canvas.drawCircle(
        center,
        radius,
        Paint()..color = color,
      );

      final textPainter = TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: String.fromCharCode(effectiveFallback.codePoint),
          style: TextStyle(
            fontSize: size * 0.44,
            fontFamily: effectiveFallback.fontFamily,
            package: effectiveFallback.fontPackage,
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
    }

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
