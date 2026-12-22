import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/app_config.dart';

/// Almacenamiento de sesión Supabase que recarga `SharedPreferences` antes de leer,
/// evitando colisiones de *refresh tokens* entre el *isolate* de UI y el de segundo plano.
class _ReloadingSharedPrefsLocalStorage extends LocalStorage {
  _ReloadingSharedPrefsLocalStorage({required this.persistSessionKey});

  final String persistSessionKey;
  SharedPreferences? _prefs;

  Future<SharedPreferences> _getPrefs({bool reload = false}) async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    _prefs = prefs;
    if (reload) {
      await prefs.reload();
    }
    return prefs;
  }

  @override
  Future<void> initialize() async {
    await _getPrefs(reload: true);
  }

  @override
  Future<bool> hasAccessToken() async {
    final prefs = await _getPrefs(reload: true);
    return prefs.containsKey(persistSessionKey);
  }

  @override
  Future<String?> accessToken() async {
    final prefs = await _getPrefs(reload: true);
    return prefs.getString(persistSessionKey);
  }

  @override
  Future<void> removePersistedSession() async {
    final prefs = await _getPrefs(reload: false);
    await prefs.remove(persistSessionKey);
  }

  @override
  Future<void> persistSession(String persistSessionString) async {
    final prefs = await _getPrefs(reload: false);
    await prefs.setString(persistSessionKey, persistSessionString);
  }
}

/// Encapsula la inicialización segura de Supabase tanto en el isolate principal
/// como en el servicio en segundo plano.
class SupabaseService {
  SupabaseService._();

  static const String _refreshLockKey = 'pincoche_auth_refresh_lock_ms';
  static bool _initialized = false;
  static bool _isBackgroundIsolate = false;

  static bool get isReady => _initialized && AppConfig.isSupabaseConfigured;

  static SupabaseClient get client => Supabase.instance.client;

  static String get _persistSessionKey {
    final host = Uri.parse(AppConfig.supabaseUrl).host;
    return 'sb-${host.split('.').first}-auth-token';
  }

  static Future<bool> initialize({bool isBackgroundIsolate = false}) async {
    if (_initialized) return true;
    if (!AppConfig.isSupabaseConfigured) {
      return false;
    }

    _isBackgroundIsolate = isBackgroundIsolate;
    final authOptions = kIsWeb
        ? const FlutterAuthClientOptions()
        : FlutterAuthClientOptions(
            autoRefreshToken: !isBackgroundIsolate,
            localStorage: _ReloadingSharedPrefsLocalStorage(
              persistSessionKey: _persistSessionKey,
            ),
          );

    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      publishableKey: AppConfig.supabaseAnonKey,
      authOptions: authOptions,
    );
    _initialized = true;
    return true;
  }

  /// Sincroniza la sesión en memoria con el disco y renueva el token de forma
  /// coordinada entre *isolates* para evitar invalidar *refresh tokens* rotativos.
  static Future<bool> ensureFreshSession() async {
    if (!isReady) return false;
    if (kIsWeb) return client.auth.currentSession != null;

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final diskJson = prefs.getString(_persistSessionKey);
      if (diskJson == null || diskJson.isEmpty) {
        return client.auth.currentSession != null;
      }

      final current = client.auth.currentSession;
      final nowEpochSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      Map<String, dynamic>? decodedDisk;
      try {
        final raw = jsonDecode(diskJson);
        if (raw is Map<String, dynamic>) decodedDisk = raw;
      } catch (_) {}

      final diskAccessToken = decodedDisk?['access_token'] as String?;
      final diskExpiresAt = (decodedDisk?['expires_at'] as num?)?.toInt();
      final memoryExpiresAt = current?.expiresAt;
      final diskIsNewer =
          diskAccessToken != null &&
          diskAccessToken != current?.accessToken &&
          (diskExpiresAt ?? 0) >= (memoryExpiresAt ?? 0);

      if (current == null || diskIsNewer) {
        if (diskExpiresAt != null && diskExpiresAt > nowEpochSec + 60) {
          await client.auth.recoverSession(diskJson);
          return client.auth.currentSession != null;
        }
      }

      final active = client.auth.currentSession;
      final activeExpiresAt = active?.expiresAt ?? diskExpiresAt;
      final needsRefresh =
          active == null ||
          activeExpiresAt == null ||
          (activeExpiresAt - nowEpochSec) <= 120;

      if (!needsRefresh) return true;

      final lockMs = prefs.getInt(_refreshLockKey) ?? 0;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      if (_isBackgroundIsolate && (nowMs - lockMs) < 15000) {
        // Otro isolate acaba de iniciar un refresco: esperar y releer sin colisionar.
        return client.auth.currentSession != null;
      }

      await prefs.setInt(_refreshLockKey, nowMs);
      try {
        await client.auth.recoverSession(diskJson);
      } catch (_) {
        // Si falló por red temporal, conservamos sesión en disco sin expulsar.
      }
      return client.auth.currentSession != null;
    } catch (_) {
      return client.auth.currentSession != null;
    }
  }
}
