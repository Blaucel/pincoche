import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/services/tracking_storage_service.dart';

/// Captura global de errores no controlados de Flutter y Dart para registrarlos
/// en los logs de diagnóstico y mostrar un respaldo amable en pantalla.
class GlobalErrorHandler {
  const GlobalErrorHandler._();

  static void install({required TrackingStorageService storage}) {
    final previousFlutterOnError = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      final summary = formatErrorMessage(
        details.exception,
        details.stack,
        source: 'Flutter',
      );
      unawaited(storage.appendDebugLog(summary));
      if (kDebugMode && previousFlutterOnError != null) {
        previousFlutterOnError(details);
      } else {
        FlutterError.presentError(details);
      }
    };

    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      final summary = formatErrorMessage(error, stack, source: 'Async');
      unawaited(storage.appendDebugLog(summary));
      return true;
    };

    ErrorWidget.builder = (FlutterErrorDetails details) {
      return Material(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline_rounded, size: 40),
                    const SizedBox(height: 12),
                    const Text(
                      'Algo ha fallado al mostrar esta pantalla',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'El detalle técnico se ha guardado en el registro de detección.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    };
  }

  /// Formatea un error en una línea compacta para los logs alfa.
  static String formatErrorMessage(
    Object error,
    StackTrace? stack, {
    required String source,
  }) {
    final errorText = error.toString().replaceAll('\n', ' ').trim();
    final clippedError =
        errorText.length > 220 ? '${errorText.substring(0, 220)}…' : errorText;
    final firstFrame = stack == null
        ? ''
        : stack
              .toString()
              .split('\n')
              .map((l) => l.trim())
              .firstWhere((l) => l.isNotEmpty, orElse: () => '');
    final framePart = firstFrame.isNotEmpty ? ' · $firstFrame' : '';
    return '[ERROR GLOBAL][$source] $clippedError$framePart';
  }
}
