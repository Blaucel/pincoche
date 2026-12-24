import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/app_config.dart';
import 'tracking_storage_service.dart';

/// Acción recomendada al evaluar una sesión persistida en disco antes de usar Supabase.
enum SessionRecoveryAction {
  /// No hay sesión en disco.
  none,

  /// La sesión en disco tiene un `access_token` vigente (> 120 s restantes).
  useDiskSession,

  /// El `access_token` está caducado o próximo a caducar; toca refrescar con `refresh_token`.
  refreshWithToken,

  /// Otro *isolate* acaba de iniciar un refresco: esperar antes de reintentar.
  waitForOtherIsolate,
}

/// Decisión pura (testeable) para coordinar sesiones Supabase entre UI y segundo plano
/// sin provocar `signedOut` prematuro ni colisiones de *refresh tokens*.
SessionRecoveryAction decideSessionRecoveryAction({
  required String? diskAccessToken,
  required String? diskRefreshToken,
  required int? diskExpiresAtEpochSec,
  required String? memoryAccessToken,
  required int? memoryExpiresAtEpochSec,
  required int nowEpochSec,
  required bool isBackgroundIsolate,
  required int refreshLockMs,
  required int nowMs,
}) {
  final hasDiskToken = diskAccessToken != null && diskAccessToken.isNotEmpty;
  final hasRefreshToken =
      diskRefreshToken != null && diskRefreshToken.isNotEmpty;
  if (!hasDiskToken && !hasRefreshToken) {
    return SessionRecoveryAction.none;
  }

  final diskIsValid =
      hasDiskToken &&
      diskExpiresAtEpochSec != null &&
      (diskExpiresAtEpochSec - nowEpochSec) > 120;
  final diskIsNewerOrMissingInMem =
      memoryAccessToken == null ||
      (diskAccessToken != memoryAccessToken &&
          (diskExpiresAtEpochSec ?? 0) >= (memoryExpiresAtEpochSec ?? 0));

  if (diskIsValid && diskIsNewerOrMissingInMem) {
    return SessionRecoveryAction.useDiskSession;
  }

  final memoryIsValid =
      memoryAccessToken != null &&
      memoryExpiresAtEpochSec != null &&
      (memoryExpiresAtEpochSec - nowEpochSec) > 120;
  if (memoryIsValid) {
    return SessionRecoveryAction.none;
  }

  if (!hasRefreshToken) {
    return SessionRecoveryAction.none;
  }

  if (isBackgroundIsolate && (nowMs - refreshLockMs) < 15000) {
    return SessionRecoveryAction.waitForOtherIsolate;
  }

  return SessionRecoveryAction.refreshWithToken;
}

/// Almacenamiento de sesión Supabase que recarga `SharedPreferences` antes de leer
/// y protege la sesión frente a borrados accidentales desde el *isolate* en segundo plano.
class _ReloadingSharedPrefsLocalStorage extends LocalStorage {
  _ReloadingSharedPrefsLocalStorage({
    required this.persistSessionKey,
    required this.protectAgainstBackgroundRemoval,
  });

  final String persistSessionKey;
  final bool Function() protectAgainstBackgroundRemoval;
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
    if (protectAgainstBackgroundRemoval()) {
      return;
    }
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
  static bool _explicitSignOutInProgress = false;
  static bool _refreshInFlight = false;

  static bool get isReady => _initialized && AppConfig.isSupabaseConfigured;

  static SupabaseClient get client => Supabase.instance.client;

  static String get _persistSessionKey {
    final host = Uri.parse(AppConfig.supabaseUrl).host;
    return 'sb-${host.split('.').first}-auth-token';
  }

  /// Permite que el almacenamiento autorice borrar la sesión solo durante un cierre explícito.
  static void setExplicitSignOutInProgress(bool value) {
    _explicitSignOutInProgress = value;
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
              protectAgainstBackgroundRemoval: () =>
                  _isBackgroundIsolate && !_explicitSignOutInProgress,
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

  static Map<String, dynamic>? _decodeSessionMap(String raw) {
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  /// Sincroniza la sesión con disco y renueva el token usando `refreshSession()`
  /// (nunca `recoverSession()` en el isolate de fondo con `autoRefreshToken: false`,
  /// ya que `gotrue` borraría la sesión al expirar el `access_token` de 1 hora).
  static Future<bool> ensureFreshSession({
    TrackingStorageService? storage,
  }) async {
    if (!isReady) return false;
    if (kIsWeb) return client.auth.currentSession != null;
    if (_refreshInFlight) return client.auth.currentSession != null;

    final source = _isBackgroundIsolate ? 'bg' : 'ui';
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final diskJson = prefs.getString(_persistSessionKey);
      if (diskJson == null || diskJson.isEmpty) {
        return client.auth.currentSession != null;
      }

      final decodedDisk = _decodeSessionMap(diskJson);
      final diskAccessToken = decodedDisk?['access_token'] as String?;
      final diskRefreshToken = decodedDisk?['refresh_token'] as String?;
      final diskExpiresAt = (decodedDisk?['expires_at'] as num?)?.toInt();
      final current = client.auth.currentSession;
      final nowEpochSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final lockMs = prefs.getInt(_refreshLockKey) ?? 0;

      final action = decideSessionRecoveryAction(
        diskAccessToken: diskAccessToken,
        diskRefreshToken: diskRefreshToken,
        diskExpiresAtEpochSec: diskExpiresAt,
        memoryAccessToken: current?.accessToken,
        memoryExpiresAtEpochSec: current?.expiresAt,
        nowEpochSec: nowEpochSec,
        isBackgroundIsolate: _isBackgroundIsolate,
        refreshLockMs: lockMs,
        nowMs: nowMs,
      );

      if (action == SessionRecoveryAction.waitForOtherIsolate) {
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        await prefs.reload();
        final freshRaw = prefs.getString(_persistSessionKey);
        if (freshRaw == null || freshRaw.isEmpty) {
          return client.auth.currentSession != null;
        }
        final freshDisk = _decodeSessionMap(freshRaw);
        final freshAccess = freshDisk?['access_token'] as String?;
        final freshExpires = (freshDisk?['expires_at'] as num?)?.toInt();
        final freshNowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        if (freshAccess != null &&
            freshExpires != null &&
            (freshExpires - freshNowSec) > 120) {
          await client.auth.setInitialSession(freshRaw);
          await storage?.appendDebugLog(
            'Auth ($source): sesión actualizada desde otro isolate.',
          );
          return true;
        }
        return client.auth.currentSession != null;
      }

      if (action == SessionRecoveryAction.useDiskSession) {
        await client.auth.setInitialSession(diskJson);
        await storage?.appendDebugLog(
          'Auth ($source): sesión vigente recuperada desde disco.',
        );
        return client.auth.currentSession != null;
      }

      if (action == SessionRecoveryAction.none) {
        return client.auth.currentSession != null;
      }

      // action == SessionRecoveryAction.refreshWithToken
      _refreshInFlight = true;
      await prefs.setInt(_refreshLockKey, nowMs);
      try {
        final response = await client.auth.refreshSession(diskRefreshToken);
        final newExp = response.session?.expiresAt;
        final minsLeft = newExp == null
            ? '?'
            : ((newExp - (DateTime.now().millisecondsSinceEpoch ~/ 1000)) ~/ 60)
                  .toString();
        await storage?.appendDebugLog(
          'Auth ($source): token renovado correctamente (expira en ~$minsLeft min).',
        );
        return response.session != null;
      } on AuthRetryableFetchException catch (e) {
        await storage?.appendDebugLog(
          'Auth ($source): renovación pospuesta por red (${e.message}).',
        );
        return client.auth.currentSession != null;
      } on AuthException catch (e) {
        // Si el otro isolate rotó el refresh_token justo antes, recuperar la nueva sesión del disco.
        await Future<void>.delayed(const Duration(milliseconds: 900));
        await prefs.reload();
        final afterRaw = prefs.getString(_persistSessionKey);
        if (afterRaw != null && afterRaw.isNotEmpty) {
          final afterDisk = _decodeSessionMap(afterRaw);
          final afterRefresh = afterDisk?['refresh_token'] as String?;
          final afterAccess = afterDisk?['access_token'] as String?;
          final afterExp = (afterDisk?['expires_at'] as num?)?.toInt();
          final afterNowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
          if (afterRefresh != null &&
              afterRefresh != diskRefreshToken &&
              afterAccess != null &&
              afterExp != null &&
              (afterExp - afterNowSec) > 60) {
            await client.auth.setInitialSession(afterRaw);
            await storage?.appendDebugLog(
              'Auth ($source): colisión evitada, recuperado token nuevo desde disco.',
            );
            return true;
          }
        }
        await storage?.appendDebugLog(
          'Auth ($source): fallo al renovar token (code=${e.code ?? 'unknown'}, msg=${e.message}).',
        );
        return client.auth.currentSession != null;
      } finally {
        _refreshInFlight = false;
      }
    } catch (e) {
      await storage?.appendDebugLog(
        'Auth ($source): error inesperado sincronizando sesión ($e).',
      );
      return client.auth.currentSession != null;
    }
  }
}
