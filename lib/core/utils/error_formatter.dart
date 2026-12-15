import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

/// Convierte excepciones técnicas en mensajes claros y seguros para el usuario.
///
/// Evita exponer trazas, esquemas SQL, códigos internos o detalles de servidor
/// en la interfaz de usuario.
class ErrorFormatter {
  const ErrorFormatter._();

  static const List<String> _safeBusinessMessages = [
    'Invitación no válida',
    'La invitación ha caducado',
    'La invitación ya alcanzó el límite de usos',
    'Solo un administrador del grupo puede crear invitaciones',
    'No puedes quitar al último administrador mientras haya otros miembros en el grupo',
    'No se puede cambiar el grupo de un vehículo',
    'La fecha de aparcamiento no es válida',
    'Debes iniciar sesión antes de unirte a un grupo',
  ];

  static String friendlyMessage(
    Object error, {
    String fallback = 'No se pudo completar la operación. Inténtalo de nuevo.',
  }) {
    if (error is TimeoutException || error is http.ClientException) {
      return 'Sin conexión a internet. Comprueba tu red e inténtalo de nuevo.';
    }

    if (error is PostgrestException) {
      final safe = _extractSafeBusinessMessage(error.message);
      if (safe != null) return safe;
      if (error.code == '42501' || error.code == 'PGRST301') {
        return 'No tienes permisos para realizar esta acción.';
      }
      if (error.code == '23514' || error.code == '22001') {
        return 'Alguno de los datos introducidos no es válido.';
      }
      return fallback;
    }

    if (error is AuthException) {
      final lower = error.message.toLowerCase();
      if (lower.contains('expired') ||
          lower.contains('invalid jwt') ||
          lower.contains('refresh token') ||
          lower.contains('session')) {
        return 'Tu sesión ha caducado. Vuelve a iniciar sesión.';
      }
      if (lower.contains('cancel')) {
        return 'Inicio de sesión cancelado.';
      }
      if (lower.contains('network') ||
          lower.contains('socket') ||
          lower.contains('host')) {
        return 'Sin conexión a internet. Comprueba tu red e inténtalo de nuevo.';
      }
      return fallback;
    }

    final raw = error.toString();
    final safe = _extractSafeBusinessMessage(raw);
    if (safe != null) return safe;

    final lower = raw.toLowerCase();
    if (lower.contains('socketexception') ||
        lower.contains('failed host lookup') ||
        lower.contains('clientexception') ||
        lower.contains('handshakeexception') ||
        lower.contains('connection refused') ||
        lower.contains('network is unreachable')) {
      return 'Sin conexión a internet. Comprueba tu red e inténtalo de nuevo.';
    }
    if (lower.contains('cancel')) {
      return 'Operación cancelada.';
    }
    if (lower.contains('permission') || lower.contains('denied')) {
      return 'Faltan permisos necesarios para realizar esta acción.';
    }

    return fallback;
  }

  static String? _extractSafeBusinessMessage(String text) {
    for (final msg in _safeBusinessMessages) {
      if (text.contains(msg)) return '$msg.';
    }
    return null;
  }
}
