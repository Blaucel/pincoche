import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Geocodificación inversa sin claves usando OpenStreetMap Nominatim.
///
/// Traduce coordenadas GPS a una dirección breve legible (calle y zona)
/// para mostrarla en las notificaciones y avisos de aparcamiento.
class ReverseGeocodingService {
  ReverseGeocodingService({
    http.Client? client,
    this.timeout = const Duration(seconds: 3),
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null;

  final http.Client _client;
  final bool _ownsClient;
  final Duration timeout;

  /// Obtiene una etiqueta breve de dirección o `null` si no hay conexión
  /// o Nominatim no devuelve datos válidos dentro del tiempo límite.
  Future<String?> reverseGeocode({
    required double latitude,
    required double longitude,
  }) async {
    final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
      'format': 'jsonv2',
      'lat': latitude.toStringAsFixed(6),
      'lon': longitude.toStringAsFixed(6),
      'zoom': '18',
      'addressdetails': '1',
    });

    try {
      final response = await _client
          .get(
            uri,
            headers: const {
              'User-Agent': 'pinCoche/0.2.0 (+https://pincoche.app)',
              'Accept-Language': 'es,en;q=0.5',
            },
          )
          .timeout(timeout);
      if (response.statusCode != 200) return null;

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return null;
      return formatAddressFromNominatim(decoded);
    } on TimeoutException {
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Extrae un texto corto (p. ej. "Calle Mayor 12, Centro") a partir de la
  /// respuesta JSONv2 de Nominatim.
  static String? formatAddressFromNominatim(Map<String, dynamic> payload) {
    final addressRaw = payload['address'];
    if (addressRaw is Map) {
      final address = addressRaw.cast<Object?, Object?>();
      String? pick(List<String> keys) {
        for (final key in keys) {
          final val = address[key];
          if (val is String && val.trim().isNotEmpty) {
            return val.trim();
          }
        }
        return null;
      }

      final street = pick([
        'road',
        'pedestrian',
        'residential',
        'footway',
        'path',
        'cycleway',
        'square',
        'place',
      ]);
      final houseNumber = pick(['house_number']);
      final area = pick([
        'neighbourhood',
        'suburb',
        'quarter',
        'city_district',
        'village',
        'town',
        'city',
        'municipality',
      ]);

      final primary = switch ((street, houseNumber)) {
        (final String s, final String n) => '$s $n',
        (final String s, null) => s,
        (null, _) => pick(['amenity', 'shop', 'building', 'leisure', 'tourism']),
      };

      if (primary != null && area != null && primary != area) {
        return '$primary, $area';
      }
      if (primary != null) return primary;
      if (area != null) return area;
    }

    final displayName = payload['display_name'];
    if (displayName is String && displayName.trim().isNotEmpty) {
      final parts = displayName
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .take(2)
          .toList();
      if (parts.isNotEmpty) {
        return parts.join(', ');
      }
    }
    return null;
  }

  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }
}
