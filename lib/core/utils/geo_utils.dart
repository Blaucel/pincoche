import 'package:material_ui/material_ui.dart';
import 'package:latlong2/latlong.dart';

/// Color popular de vehículo con su nombre legible.
class VehicleColorOption {
  const VehicleColorOption(this.name, this.hex);
  final String name;
  final String hex;
}

/// Utilidades geográficas y de formato para `pinCoche`.
class GeoUtils {
  const GeoUtils._();

  static const Distance _distance = Distance();

  /// Colores más comunes de vehículos ordenados por popularidad.
  static const List<VehicleColorOption> popularVehicleColors = [
    VehicleColorOption('Blanco', '#FFFFFF'),
    VehicleColorOption('Negro', '#111827'),
    VehicleColorOption('Plata', '#C0C6CE'),
    VehicleColorOption('Gris', '#6B7280'),
    VehicleColorOption('Azul', '#2563EB'),
    VehicleColorOption('Rojo', '#DC2626'),
    VehicleColorOption('Beige', '#D6C3A5'),
    VehicleColorOption('Amarillo', '#EAB308'),
    VehicleColorOption('Verde', '#16A34A'),
    VehicleColorOption('Marrón', '#78350F'),
    VehicleColorOption('Naranja', '#EA580C'),
  ];

  /// Distancia en metros entre dos coordenadas WGS84.
  static double distanceMeters(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    return _distance.as(
      LengthUnit.Meter,
      LatLng(lat1, lon1),
      LatLng(lat2, lon2),
    );
  }

  /// Formato legible de distancia (`85 m`, `1,4 km`).
  static String formatDistance(double meters) {
    if (meters < 1000) {
      return '${meters.round()} m';
    }
    final km = meters / 1000.0;
    return '${km.toStringAsFixed(1)} km';
  }

  /// Convierte un `#RRGGBB` en [Color] con fallback seguro.
  static Color parseColorHex(String hex, {Color fallback = const Color(0xFF0D9488)}) {
    final cleaned = hex.replaceFirst('#', '').trim();
    if (cleaned.length != 6) return fallback;
    final parsed = int.tryParse('FF$cleaned', radix: 16);
    if (parsed == null) return fallback;
    return Color(parsed);
  }

  /// Convierte un [Color] en formato `#RRGGBB` en mayúsculas.
  static String colorToHex(Color color) {
    final rgb = (color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0');
    return '#${rgb.toUpperCase()}';
  }

  /// Devuelve un color de icono con alto contraste sobre el fondo dado.
  static Color contrastingIconColor(Color background) {
    return background.computeLuminance() > 0.55
        ? const Color(0xFF0F172A)
        : Colors.white;
  }

  static bool isLightColor(Color color) => color.computeLuminance() > 0.72;

  static const List<String> vehicleIconKeys = [
    'car',
    'suv',
    'moto',
    'van',
    'electric',
  ];

  static IconData vehicleIconData(String iconKey) {
    return switch (iconKey) {
      'suv' => Icons.airport_shuttle_rounded,
      'moto' => Icons.two_wheeler_rounded,
      'van' => Icons.local_shipping_rounded,
      'electric' => Icons.electric_car_rounded,
      _ => Icons.directions_car_rounded,
    };
  }

  static String vehicleIconLabel(String iconKey) {
    return switch (iconKey) {
      'suv' => 'Familiar',
      'moto' => 'Moto',
      'van' => 'Furgoneta',
      'electric' => 'Eléctrico',
      _ => 'Coche',
    };
  }
}
