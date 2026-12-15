import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pincoche/data/services/walking_route_service.dart';
import 'package:pincoche/domain/models/walking_route.dart';

void main() {
  String encodePolyline6(List<RoutePoint> pts) {
    final sb = StringBuffer();
    var prevLat = 0;
    var prevLon = 0;
    void writeSigned(int val) {
      var v = val < 0 ? ~(val << 1) : (val << 1);
      while (v >= 0x20) {
        sb.writeCharCode((0x20 | (v & 0x1f)) + 63);
        v >>= 5;
      }
      sb.writeCharCode(v + 63);
    }

    for (final p in pts) {
      final lat = (p.latitude * 1e6).round();
      final lon = (p.longitude * 1e6).round();
      writeSigned(lat - prevLat);
      writeSigned(lon - prevLon);
      prevLat = lat;
      prevLon = lon;
    }
    return sb.toString();
  }

  const sampleOsrmFootResponse = {
    'code': 'Ok',
    'routes': [
      {
        'distance': 420.5,
        'duration': 312.0,
        'geometry': {
          'type': 'LineString',
          'coordinates': [
            [-3.6920, 40.4210],
            [-3.6905, 40.4202],
            [-3.6887, 40.4192],
          ],
        },
        'legs': [
          {
            'steps': [
              {
                'distance': 150.0,
                'duration': 110.0,
                'name': 'Calle de Serrano',
                'maneuver': {
                  'type': 'depart',
                  'location': [-3.6920, 40.4210],
                },
              },
              {
                'distance': 200.0,
                'duration': 150.0,
                'name': 'Calle de Alcalá',
                'maneuver': {
                  'type': 'turn',
                  'modifier': 'right',
                  'location': [-3.6905, 40.4202],
                },
              },
              {
                'distance': 0.0,
                'duration': 0.0,
                'name': 'Calle de Alcalá',
                'maneuver': {
                  'type': 'arrive',
                  'location': [-3.6887, 40.4192],
                },
              },
            ],
          },
        ],
      },
    ],
  };

  test('decodeValhallaPolyline decodifica precisión 6 correctamente', () {
    const input = [
      RoutePoint(latitude: 40.4214, longitude: -3.6918),
      RoutePoint(latitude: 40.4196, longitude: -3.6928),
      RoutePoint(latitude: 40.4192, longitude: -3.6887),
    ];
    final encoded = encodePolyline6(input);
    final decoded = WalkingRouteService.decodeValhallaPolyline(encoded);

    expect(decoded, hasLength(3));
    expect(decoded[0].latitude, closeTo(40.4214, 1e-6));
    expect(decoded[0].longitude, closeTo(-3.6918, 1e-6));
    expect(decoded[2].latitude, closeTo(40.4192, 1e-6));
    expect(decoded[2].longitude, closeTo(-3.6887, 1e-6));

    // Decodificación real de una forma de Valhalla sobre Madrid con deltas negativos
    final realSample = WalkingRouteService.decodeValhallaPolyline(
      r'ibcblAvoi`FVaBek@mRyQgGgGsBma@oMsLgAaFeB',
    );
    expect(realSample, isNotEmpty);
    for (final pt in realSample) {
      expect(pt.latitude, inInclusiveRange(40.40, 40.45));
      expect(pt.longitude, inInclusiveRange(-3.72, -3.65));
    }
    final boundsRoute = WalkingRoute(
      vehicleId: 'v1',
      vehicleName: 'Golf',
      origin: realSample.first,
      destination: realSample.last,
      points: realSample,
      distanceMeters: 600,
      durationSeconds: 450,
      steps: const [],
    );
    final b = boundsRoute.bounds;
    expect(b.maxLat - b.minLat, lessThan(0.02));
    expect(b.maxLon - b.minLon, lessThan(0.02));
  });

  test('fetchWalkingRoute usa Valhalla pedestrian evitando túneles', () async {
    const routePts = [
      RoutePoint(latitude: 40.4214, longitude: -3.6918),
      RoutePoint(latitude: 40.4197, longitude: -3.6925),
      RoutePoint(latitude: 40.4192, longitude: -3.6887),
    ];
    final encodedShape = encodePolyline6(routePts);

    final client = MockClient((request) async {
      expect(request.url.host, 'valhalla1.openstreetmap.de');
      final jsonParam = jsonDecode(request.url.queryParameters['json']!)
          as Map<String, dynamic>;
      expect(jsonParam['costing'], 'pedestrian');
      final dirs = jsonParam['directions_options'] as Map<String, dynamic>;
      expect(dirs['language'], 'es-ES');
      final locs = (jsonParam['locations'] as List).cast<Map<String, dynamic>>();
      final loc0Filter = locs[0]['search_filter'] as Map<String, dynamic>;
      final loc1Filter = locs[1]['search_filter'] as Map<String, dynamic>;
      expect(loc0Filter['exclude_tunnel'], isTrue);
      expect(loc1Filter['exclude_tunnel'], isTrue);

      return http.Response(
        jsonEncode({
          'trip': {
            'summary': {'length': 0.608, 'time': 494.5},
            'legs': [
              {
                'shape': encodedShape,
                'maneuvers': [
                  {
                    'type': 1,
                    'instruction': 'Camine hacia el suroeste.',
                    'length': 0.25,
                    'time': 200.0,
                    'begin_shape_index': 0,
                  },
                  {
                    'type': 10,
                    'instruction': 'Gire a la derecha hacia the crosswalk.',
                    'length': 0.358,
                    'time': 294.5,
                    'begin_shape_index': 1,
                  },
                  {
                    'type': 4,
                    'instruction': 'Ha llegado a su destino.',
                    'length': 0.0,
                    'time': 0.0,
                    'begin_shape_index': 2,
                  },
                ],
              },
            ],
          },
        }),
        200,
      );
    });
    final service = WalkingRouteService(client: client);

    final route = await service.fetchWalkingRoute(
      vehicleId: 'v1',
      vehicleName: 'Golf Gris',
      origin: const RoutePoint(latitude: 40.4214, longitude: -3.6918),
      destination: const RoutePoint(latitude: 40.4192, longitude: -3.6887),
    );

    expect(route.isFallbackStraightLine, isFalse);
    expect(route.points, hasLength(3));
    expect(route.distanceMeters, closeTo(608.0, 0.1));
    expect(route.durationSeconds, closeTo(494.5, 0.1));
    expect(route.estimatedMinutes, 9);
    expect(route.steps, hasLength(3));
    expect(route.steps[0].maneuverType, 'depart');
    expect(
      route.steps[1].instruction,
      'Gire a la derecha hacia el paso de peatones.',
    );
    expect(route.steps[1].maneuverType, 'turn');
    expect(route.steps[1].maneuverModifier, 'right');
    expect(route.steps[2].maneuverType, 'arrive');
  });

  test('fetchWalkingRoute cae a FOSSGIS OSRM foot y nunca usa servidor de coche', () async {
    final visitedHosts = <String>[];
    final client = MockClient((request) async {
      visitedHosts.add(request.url.host);
      if (request.url.host == 'valhalla1.openstreetmap.de') {
        return http.Response('Service Unavailable', 503);
      }
      expect(request.url.host, 'routing.openstreetmap.de');
      expect(request.url.path, contains('/routed-foot/route/v1/foot/'));
      return http.Response(jsonEncode(sampleOsrmFootResponse), 200);
    });
    final service = WalkingRouteService(client: client);

    final route = await service.fetchWalkingRoute(
      vehicleId: 'v1',
      vehicleName: 'Golf Gris',
      origin: const RoutePoint(latitude: 40.4210, longitude: -3.6920),
      destination: const RoutePoint(latitude: 40.4192, longitude: -3.6887),
    );

    expect(visitedHosts, isNot(contains('router.project-osrm.org')));
    expect(route.isFallbackStraightLine, isFalse);
    expect(route.points, hasLength(3));
    expect(route.steps[0].instruction, 'Sal por Calle de Serrano');
  });

  test('fetchWalkingRoute cae a línea directa si ningún servidor responde', () async {
    final client = MockClient((_) async => http.Response('error', 500));
    final service = WalkingRouteService(client: client);

    final route = await service.fetchWalkingRoute(
      vehicleId: 'v1',
      vehicleName: 'Golf Gris',
      origin: const RoutePoint(latitude: 40.4210, longitude: -3.6920),
      destination: const RoutePoint(latitude: 40.4192, longitude: -3.6887),
    );

    expect(route.isFallbackStraightLine, isTrue);
    expect(route.points, hasLength(2));
    expect(route.distanceMeters, greaterThan(200));
    expect(route.steps, hasLength(1));
  });
}
