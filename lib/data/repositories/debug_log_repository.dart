import 'package:flutter/foundation.dart';

import '../services/supabase_service.dart';

/// Registro sincronizado de logs de diagnóstico por dispositivo en fase alfa.
@immutable
class DeviceDebugLogRecord {
  const DeviceDebugLogRecord({
    required this.deviceLabel,
    required this.appVersion,
    required this.logsText,
    required this.updatedAt,
  });

  final String deviceLabel;
  final String appVersion;
  final String logsText;
  final DateTime updatedAt;

  factory DeviceDebugLogRecord.fromJson(Map<String, dynamic> json) {
    return DeviceDebugLogRecord(
      deviceLabel: (json['device_label'] as String?) ?? 'Dispositivo',
      appVersion: (json['app_version'] as String?) ?? '',
      logsText: (json['logs_text'] as String?) ?? '',
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }
}

/// Persiste y consulta `device_debug_logs` por usuario autenticado en Supabase.
class DebugLogRepository {
  static const int _maxPayloadChars = 115000;

  Future<void> upsertDeviceLogs({
    required String deviceLabel,
    required String appVersion,
    required List<String> lines,
  }) async {
    if (!SupabaseService.isReady) return;
    final user = SupabaseService.client.auth.currentUser;
    if (user == null) return;

    final safeLabel = deviceLabel.trim().isEmpty ? 'Dispositivo' : deviceLabel.trim();
    final clippedLabel =
        safeLabel.length > 80 ? safeLabel.substring(0, 80) : safeLabel;

    var joined = lines.join('\n');
    if (joined.length > _maxPayloadChars) {
      joined = joined.substring(0, _maxPayloadChars);
    }

    await SupabaseService.client.from('device_debug_logs').upsert({
      'user_id': user.id,
      'device_label': clippedLabel,
      'app_version': appVersion,
      'logs_text': joined,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, onConflict: 'user_id,device_label');
  }

  Future<List<DeviceDebugLogRecord>> fetchMyDeviceLogs() async {
    if (!SupabaseService.isReady) return const [];
    if (SupabaseService.client.auth.currentUser == null) return const [];

    final rows = await SupabaseService.client
        .from('device_debug_logs')
        .select('device_label, app_version, logs_text, updated_at')
        .order('updated_at', ascending: false);

    return (rows as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .map(DeviceDebugLogRecord.fromJson)
        .toList();
  }

  Future<void> deleteMyDeviceLogs(String deviceLabel) async {
    if (!SupabaseService.isReady) return;
    final user = SupabaseService.client.auth.currentUser;
    if (user == null) return;

    await SupabaseService.client
        .from('device_debug_logs')
        .delete()
        .eq('user_id', user.id)
        .eq('device_label', deviceLabel);
  }
}
