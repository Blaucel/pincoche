import 'dart:math' as math;

/// Coordenada geográfica simple dentro de una ruta peatonal.
class RoutePoint {
  const RoutePoint({
    required this.latitude,
    required this.longitude,
  });

  final double latitude;
  final double longitude;
}

/// Paso individual de navegación a pie generado por OSRM.
class RouteStep {
  const RouteStep({
    required this.instruction,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.maneuverType,
    required this.location,
    this.maneuverModifier,
  });

  final String instruction;
  final double distanceMeters;
  final double durationSeconds;
  final String maneuverType;
  final String? maneuverModifier;
  final RoutePoint location;
}

/// Ruta peatonal completa desde la ubicación del usuario hasta un vehículo.
class WalkingRoute {
  const WalkingRoute({
    required this.vehicleId,
    required this.vehicleName,
    required this.origin,
    required this.destination,
    required this.points,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.steps,
    this.isFallbackStraightLine = false,
  });

  final String vehicleId;
  final String vehicleName;
  final RoutePoint origin;
  final RoutePoint destination;
  final List<RoutePoint> points;
  final double distanceMeters;
  final double durationSeconds;
  final List<RouteStep> steps;
  final bool isFallbackStraightLine;

  int get estimatedMinutes => (durationSeconds / 60).ceil().clamp(1, 999);

  ({double minLat, double minLon, double maxLat, double maxLon}) get bounds {
    final all = <RoutePoint>[origin, destination, ...points];
    var minLat = all.first.latitude;
    var maxLat = all.first.latitude;
    var minLon = all.first.longitude;
    var maxLon = all.first.longitude;
    for (final p in all.skip(1)) {
      minLat = math.min(minLat, p.latitude);
      maxLat = math.max(maxLat, p.latitude);
      minLon = math.min(minLon, p.longitude);
      maxLon = math.max(maxLon, p.longitude);
    }
    return (minLat: minLat, minLon: minLon, maxLat: maxLat, maxLon: maxLon);
  }
}
