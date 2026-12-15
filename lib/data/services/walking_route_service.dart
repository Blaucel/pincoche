import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../core/utils/geo_utils.dart';
import '../../domain/models/walking_route.dart';

/// Servicio open-source para calcular rutas peatonales dentro de la app.
///
/// Usa como motor principal FOSSGIS Valhalla (`costing: pedestrian`) evitando
/// túneles subterráneos al ajustar el punto de inicio/fin, y FOSSGIS OSRM Foot
/// como respaldo exclusivamente peatonal.
class WalkingRouteService {
  WalkingRouteService({this._client});

  final http.Client? _client;

  static const String _valhallaUrl = 'https://valhalla1.openstreetmap.de/route';
  static const String _fossgisFootUrl =
      'https://routing.openstreetmap.de/routed-foot/route/v1/foot';

  static const Map<String, String> _requestHeaders = {
    'Accept': 'application/json',
    if (!kIsWeb) 'User-Agent': 'pinCoche/1.0 (open-source family parking app)',
  };

  static bool _isValidPoint(RoutePoint p) {
    return p.latitude.isFinite &&
        p.longitude.isFinite &&
        p.latitude >= -90.0 &&
        p.latitude <= 90.0 &&
        p.longitude >= -180.0 &&
        p.longitude <= 180.0;
  }

  /// Obtiene la ruta a pie entre [origin] y [destination].
  ///
  /// Si ningún servidor peatonal responde a tiempo, devuelve una ruta de
  /// respaldo en línea recta con la distancia Haversine.
  Future<WalkingRoute> fetchWalkingRoute({
    required String vehicleId,
    required String vehicleName,
    required RoutePoint origin,
    required RoutePoint destination,
  }) async {
    if (!_isValidPoint(origin) || !_isValidPoint(destination)) {
      return _buildStraightLineFallback(
        vehicleId: vehicleId,
        vehicleName: vehicleName,
        origin: _isValidPoint(origin)
            ? origin
            : const RoutePoint(latitude: 0, longitude: 0),
        destination: _isValidPoint(destination)
            ? destination
            : const RoutePoint(latitude: 0, longitude: 0),
      );
    }

    final ownsClient = _client == null;
    final client = _client ?? http.Client();

    try {
      final valhallaRoute = await _fetchFromValhallaPedestrian(
        client: client,
        vehicleId: vehicleId,
        vehicleName: vehicleName,
        origin: origin,
        destination: destination,
      );
      if (valhallaRoute != null) return valhallaRoute;

      final osrmFootRoute = await _fetchFromFossgisOsrmFoot(
        client: client,
        vehicleId: vehicleId,
        vehicleName: vehicleName,
        origin: origin,
        destination: destination,
      );
      if (osrmFootRoute != null) return osrmFootRoute;
    } finally {
      if (ownsClient) {
        client.close();
      }
    }

    return _buildStraightLineFallback(
      vehicleId: vehicleId,
      vehicleName: vehicleName,
      origin: origin,
      destination: destination,
    );
  }

  Future<WalkingRoute?> _fetchFromValhallaPedestrian({
    required http.Client client,
    required String vehicleId,
    required String vehicleName,
    required RoutePoint origin,
    required RoutePoint destination,
  }) async {
    try {
      final payload = jsonEncode({
        'locations': [
          {
            'lat': origin.latitude,
            'lon': origin.longitude,
            'search_filter': {'exclude_tunnel': true},
          },
          {
            'lat': destination.latitude,
            'lon': destination.longitude,
            'search_filter': {'exclude_tunnel': true},
          },
        ],
        'costing': 'pedestrian',
        'directions_options': {
          'units': 'kilometers',
          'language': 'es-ES',
        },
      });
      final uri = Uri.parse(
        '$_valhallaUrl?json=${Uri.encodeQueryComponent(payload)}',
      );
      final response = await client
          .get(uri, headers: _requestHeaders)
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return null;

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return null;
      final trip = decoded['trip'];
      if (trip is! Map<String, dynamic>) return null;
      final legs = trip['legs'];
      if (legs is! List || legs.isEmpty) return null;

      final leg = legs.first as Map<String, dynamic>;
      final encodedShape = leg['shape'] as String?;
      final decodedPoints = encodedShape != null && encodedShape.isNotEmpty
          ? decodeValhallaPolyline(encodedShape)
          : const <RoutePoint>[];
      final points =
          decodedPoints.length >= 2 ? decodedPoints : [origin, destination];

      final summary = trip['summary'] as Map<String, dynamic>? ?? const {};
      final distanceKm = (summary['length'] as num?)?.toDouble();
      final distanceMeters = distanceKm != null
          ? distanceKm * 1000.0
          : GeoUtils.distanceMeters(
              origin.latitude,
              origin.longitude,
              destination.latitude,
              destination.longitude,
            );
      final durationSeconds =
          (summary['time'] as num?)?.toDouble() ?? (distanceMeters / 1.35);

      final rawManeuvers = leg['maneuvers'];
      final steps = <RouteStep>[];
      if (rawManeuvers is List) {
        for (final item in rawManeuvers) {
          if (item is! Map<String, dynamic>) continue;
          final rawInstruction = ((item['instruction'] as String?) ?? '')
              .trim()
              .replaceAll(
                RegExp('the crosswalk', caseSensitive: false),
                'el paso de peatones',
              );
          final typeInt = (item['type'] as num?)?.toInt() ?? 8;
          final (maneuverType, maneuverModifier) = _mapValhallaManeuver(
            typeInt,
          );
          final shapeIndex = ((item['begin_shape_index'] as num?)?.toInt() ?? 0)
              .clamp(0, points.length - 1);
          final stepDistMeters =
              ((item['length'] as num?)?.toDouble() ?? 0.0) * 1000.0;
          final stepDurSeconds = (item['time'] as num?)?.toDouble() ?? 0.0;

          steps.add(
            RouteStep(
              instruction: rawInstruction.isNotEmpty
                  ? rawInstruction
                  : formatSpanishInstruction(
                      type: maneuverType,
                      modifier: maneuverModifier,
                      roadName: '',
                    ),
              distanceMeters: stepDistMeters,
              durationSeconds: stepDurSeconds,
              maneuverType: maneuverType,
              maneuverModifier: maneuverModifier,
              location: points[shapeIndex],
            ),
          );
        }
      }

      return WalkingRoute(
        vehicleId: vehicleId,
        vehicleName: vehicleName,
        origin: origin,
        destination: destination,
        points: points,
        distanceMeters: distanceMeters,
        durationSeconds: durationSeconds,
        steps: steps,
      );
    } catch (_) {
      return null;
    }
  }

  Future<WalkingRoute?> _fetchFromFossgisOsrmFoot({
    required http.Client client,
    required String vehicleId,
    required String vehicleName,
    required RoutePoint origin,
    required RoutePoint destination,
  }) async {
    try {
      final uri = Uri.parse(
        '$_fossgisFootUrl/${origin.longitude},${origin.latitude};'
        '${destination.longitude},${destination.latitude}'
        '?overview=full&geometries=geojson&steps=true',
      );
      final response = await client
          .get(uri, headers: _requestHeaders)
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return null;

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return null;
      if (decoded['code'] != 'Ok') return null;

      final routes = decoded['routes'];
      if (routes is! List || routes.isEmpty) return null;
      final routeJson = routes.first as Map<String, dynamic>;

      final points = _parseOsrmGeometryPoints(routeJson, origin, destination);
      final distanceMeters =
          (routeJson['distance'] as num?)?.toDouble() ??
          GeoUtils.distanceMeters(
            origin.latitude,
            origin.longitude,
            destination.latitude,
            destination.longitude,
          );
      final durationSeconds =
          (routeJson['duration'] as num?)?.toDouble() ??
          (distanceMeters / 1.35);
      final steps = _parseOsrmSteps(routeJson, destination);

      return WalkingRoute(
        vehicleId: vehicleId,
        vehicleName: vehicleName,
        origin: origin,
        destination: destination,
        points: points,
        distanceMeters: distanceMeters,
        durationSeconds: durationSeconds,
        steps: steps,
      );
    } catch (_) {
      return null;
    }
  }

  List<RoutePoint> _parseOsrmGeometryPoints(
    Map<String, dynamic> routeJson,
    RoutePoint origin,
    RoutePoint destination,
  ) {
    final geometry = routeJson['geometry'];
    final coords = geometry is Map<String, dynamic>
        ? geometry['coordinates']
        : null;
    if (coords is! List || coords.length < 2) {
      return [origin, destination];
    }

    final points = <RoutePoint>[];
    for (final raw in coords) {
      if (raw is List && raw.length >= 2) {
        final lon = (raw[0] as num).toDouble();
        final lat = (raw[1] as num).toDouble();
        points.add(RoutePoint(latitude: lat, longitude: lon));
      }
    }
    return points.length >= 2 ? points : [origin, destination];
  }

  List<RouteStep> _parseOsrmSteps(
    Map<String, dynamic> routeJson,
    RoutePoint destination,
  ) {
    final legs = routeJson['legs'];
    if (legs is! List || legs.isEmpty) return const [];
    final firstLeg = legs.first;
    if (firstLeg is! Map<String, dynamic>) return const [];
    final rawSteps = firstLeg['steps'];
    if (rawSteps is! List) return const [];

    final steps = <RouteStep>[];
    for (final item in rawSteps) {
      if (item is! Map<String, dynamic>) continue;
      final maneuver = item['maneuver'] as Map<String, dynamic>? ?? const {};
      final type = (maneuver['type'] as String?) ?? 'continue';
      final modifier = maneuver['modifier'] as String?;
      final roadName = ((item['name'] as String?) ?? '').trim();

      final rawLoc = maneuver['location'];
      final location = (rawLoc is List && rawLoc.length >= 2)
          ? RoutePoint(
              latitude: (rawLoc[1] as num).toDouble(),
              longitude: (rawLoc[0] as num).toDouble(),
            )
          : destination;

      steps.add(
        RouteStep(
          instruction: formatSpanishInstruction(
            type: type,
            modifier: modifier,
            roadName: roadName,
          ),
          distanceMeters: (item['distance'] as num?)?.toDouble() ?? 0.0,
          durationSeconds: (item['duration'] as num?)?.toDouble() ?? 0.0,
          maneuverType: type,
          maneuverModifier: modifier,
          location: location,
        ),
      );
    }
    return steps;
  }

  WalkingRoute _buildStraightLineFallback({
    required String vehicleId,
    required String vehicleName,
    required RoutePoint origin,
    required RoutePoint destination,
  }) {
    final distanceMeters = GeoUtils.distanceMeters(
      origin.latitude,
      origin.longitude,
      destination.latitude,
      destination.longitude,
    );
    final durationSeconds = distanceMeters / 1.35;
    return WalkingRoute(
      vehicleId: vehicleId,
      vehicleName: vehicleName,
      origin: origin,
      destination: destination,
      points: [origin, destination],
      distanceMeters: distanceMeters,
      durationSeconds: durationSeconds,
      isFallbackStraightLine: true,
      steps: [
        RouteStep(
          instruction:
              'Sin conexión al servidor de rutas: sigue en línea directa hacia el coche',
          distanceMeters: distanceMeters,
          durationSeconds: durationSeconds,
          maneuverType: 'depart',
          location: origin,
        ),
      ],
    );
  }

  static (String, String?) _mapValhallaManeuver(int type) {
    return switch (type) {
      1 || 2 || 3 => ('depart', null),
      4 || 5 || 6 => ('arrive', null),
      7 || 8 || 22 => ('continue', 'straight'),
      9 || 18 || 20 || 23 => ('turn', 'slight right'),
      10 => ('turn', 'right'),
      11 => ('turn', 'sharp right'),
      12 || 13 => ('turn', 'uturn'),
      14 => ('turn', 'sharp left'),
      15 => ('turn', 'left'),
      16 || 19 || 21 || 24 => ('turn', 'slight left'),
      26 || 27 => ('roundabout', null),
      _ => ('continue', 'straight'),
    };
  }

  /// Decodifica una polilínea de Valhalla con precisión 6 (`1e6`),
  /// usando aritmética pura para compatibilidad idéntica en Web (`dart2js`) y nativo.
  static List<RoutePoint> decodeValhallaPolyline(String encoded) {
    final points = <RoutePoint>[];
    var index = 0;
    var lat = 0;
    var lon = 0;
    while (index < encoded.length) {
      var b = 0;
      var factor = 1;
      var result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result += (b & 0x1f) * factor;
        factor *= 32;
      } while (b >= 0x20 && index < encoded.length);
      final dLat = (result & 1) != 0 ? -((result - 1) ~/ 2) - 1 : (result ~/ 2);
      lat += dLat;

      if (index >= encoded.length) break;

      factor = 1;
      result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result += (b & 0x1f) * factor;
        factor *= 32;
      } while (b >= 0x20 && index < encoded.length);
      final dLon = (result & 1) != 0 ? -((result - 1) ~/ 2) - 1 : (result ~/ 2);
      lon += dLon;

      final decodedLat = lat / 1e6;
      final decodedLon = lon / 1e6;
      if (decodedLat >= -90 &&
          decodedLat <= 90 &&
          decodedLon >= -180 &&
          decodedLon <= 180) {
        points.add(RoutePoint(latitude: decodedLat, longitude: decodedLon));
      }
    }
    return points;
  }

  /// Convierte una maniobra OSRM (`type`, `modifier`, `roadName`) en una
  /// indicación clara en español.
  static String formatSpanishInstruction({
    required String type,
    String? modifier,
    required String roadName,
  }) {
    final cleanRoad = roadName.trim();
    switch (type) {
      case 'depart':
        return cleanRoad.isNotEmpty
            ? 'Sal por $cleanRoad'
            : 'Inicia la ruta a pie';
      case 'arrive':
        return 'Has llegado a tu vehículo';
      case 'roundabout':
      case 'rotary':
        return cleanRoad.isNotEmpty
            ? 'En la rotonda, sal hacia $cleanRoad'
            : 'Cruza la rotonda';
      default:
        final isStraight = modifier == null || modifier == 'straight';
        final action = switch (modifier) {
          'left' => 'Gira a la izquierda',
          'right' => 'Gira a la derecha',
          'slight left' => 'Gira ligeramente a la izquierda',
          'slight right' => 'Gira ligeramente a la derecha',
          'sharp left' => 'Gira cerrado a la izquierda',
          'sharp right' => 'Gira cerrado a la derecha',
          'uturn' => 'Da media vuelta',
          _ => 'Continúa recto',
        };
        if (cleanRoad.isEmpty) return action;
        return isStraight ? '$action por $cleanRoad' : '$action hacia $cleanRoad';
    }
  }
}
