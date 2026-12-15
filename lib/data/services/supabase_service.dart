import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/app_config.dart';

/// Encapsula la inicialización segura de Supabase tanto en el isolate principal
/// como en el servicio en segundo plano.
class SupabaseService {
  SupabaseService._();

  static bool _initialized = false;

  static bool get isReady => _initialized && AppConfig.isSupabaseConfigured;

  static SupabaseClient get client => Supabase.instance.client;

  static Future<bool> initialize() async {
    if (_initialized) return true;
    if (!AppConfig.isSupabaseConfigured) {
      return false;
    }

    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      publishableKey: AppConfig.supabaseAnonKey,
    );
    _initialized = true;
    return true;
  }
}
