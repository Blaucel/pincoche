import 'package:flutter/foundation.dart';

enum GroupRole {
  admin('admin'),
  member('member');

  const GroupRole(this.value);
  final String value;

  static GroupRole fromString(String raw) {
    return raw == 'admin' ? GroupRole.admin : GroupRole.member;
  }
}

/// Grupo familiar con acceso compartido a sus vehículos.
@immutable
class FamilyGroup {
  const FamilyGroup({
    required this.id,
    required this.name,
    required this.role,
    required this.createdAt,
  });

  final String id;
  final String name;
  final GroupRole role;
  final DateTime createdAt;

  bool get isAdmin => role == GroupRole.admin;
}

/// Miembro perteneciente a un grupo familiar.
@immutable
class GroupMember {
  const GroupMember({
    required this.userId,
    required this.displayName,
    required this.avatarUrl,
    required this.role,
    required this.joinedAt,
  });

  final String userId;
  final String displayName;
  final String? avatarUrl;
  final GroupRole role;
  final DateTime joinedAt;
}

/// Invitación QR generada por un administrador del grupo.
@immutable
class GroupInvite {
  const GroupInvite({
    required this.token,
    required this.groupId,
    required this.groupName,
    required this.expiresAt,
  });

  final String token;
  final String groupId;
  final String groupName;
  final DateTime expiresAt;

  /// Payload compacto codificado dentro del QR.
  String toQrPayload() => 'pincoche://invite?token=$token';

  /// Extrae el token de un código QR escaneado (acepta URI o token plano).
  static String? parseTokenFromQr(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.scheme == 'pincoche' && uri.host == 'invite') {
      final token = uri.queryParameters['token'];
      if (token != null && token.isNotEmpty) return token;
    }
    // También acepta un token hexadecimal/alfanumérico directo si tiene longitud válida.
    if (RegExp(r'^[A-Za-z0-9_-]{16,128}$').hasMatch(trimmed)) {
      return trimmed;
    }
    return null;
  }
}

