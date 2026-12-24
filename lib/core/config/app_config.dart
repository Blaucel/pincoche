/// Configuración centralizada de la aplicación `pinCoche`.
///
/// Las credenciales de Supabase y Google OAuth se inyectan mediante
/// `--dart-define` para no exponer secretos en el código fuente.
class AppConfig {
  const AppConfig._();

  static const String appName = 'pinCoche';
  static const String defaultVersion = '0.5.1';
  static const String developerName = 'Blaucel';
  static const String githubReleasesUrl =
      'https://github.com/Blaucel/pincoche/releases/latest';
  static const String privacyPolicyUrl =
      'https://github.com/Blaucel/pincoche/blob/main/PRIVACY.md';

  static const bool demoMode = bool.fromEnvironment(
    'DEMO_MODE',
    defaultValue: false,
  );

  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: '',
  );

  static const String supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: '',
  );

  static const String googleWebClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue: '',
  );

  /// Estilo vectorial open-source basado en OpenStreetMap (OpenFreeMap Liberty).
  static const String mapStyleUrl =
      'https://tiles.openfreemap.org/styles/liberty';

  /// Estilo vectorial oscuro open-source basado en OpenStreetMap (OpenFreeMap Dark).
  static const String darkMapStyleUrl =
      'https://tiles.openfreemap.org/styles/dark';

  /// Estilo de respaldo con tiles raster estándar de OpenStreetMap.
  static const String fallbackOsmRasterStyleJson = '''
{
  "version": 8,
  "name": "OSM Raster Fallback",
  "sources": {
    "osm": {
      "type": "raster",
      "tiles": ["https://tile.openstreetmap.org/{z}/{x}/{y}.png"],
      "tileSize": 256,
      "attribution": "© OpenStreetMap contributors"
    }
  },
  "layers": [
    {
      "id": "osm-tiles",
      "type": "raster",
      "source": "osm",
      "minzoom": 0,
      "maxzoom": 19
    }
  ]
}
''';

  static bool get isSupabaseConfigured =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}

