import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../../core/utils/geo_utils.dart';
import '../../../domain/models/user_avatar.dart';

/// Avatar circular del usuario según sus preferencias (foto de Google, foto local o icono personalizado).
class UserAvatarWidget extends StatelessWidget {
  const UserAvatarWidget({
    super.key,
    required this.preference,
    required this.displayName,
    this.googlePhotoUrl,
    this.radius = 16,
  });

  final UserAvatarPreference preference;
  final String displayName;
  final String? googlePhotoUrl;
  final double radius;

  Uint8List? _decodeCustomBytes() {
    final raw = preference.photoBase64;
    if (raw == null || raw.isEmpty) return null;
    try {
      final bytes = base64Decode(raw);
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  Widget _buildIconAvatar() {
    final bg = GeoUtils.parseColorHex(
      preference.colorHex,
      fallback: const Color(0xFF0584C7),
    );
    final fg = GeoUtils.contrastingIconColor(bg);
    return CircleAvatar(
      radius: radius,
      backgroundColor: bg,
      child: Icon(
        UserAvatarCatalog.iconData(preference.iconKey),
        size: radius * 1.15,
        color: fg,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final diameter = radius * 2;
    if (preference.mode == UserAvatarMode.customPhoto) {
      final bytes = _decodeCustomBytes();
      if (bytes != null) {
        return ClipOval(
          child: Image.memory(
            bytes,
            width: diameter,
            height: diameter,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => _buildIconAvatar(),
          ),
        );
      }
    }

    final url = googlePhotoUrl;
    if (preference.mode == UserAvatarMode.googlePhoto &&
        url != null &&
        url.startsWith('https://')) {
      return ClipOval(
        child: Image.network(
          url,
          width: diameter,
          height: diameter,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _buildIconAvatar(),
        ),
      );
    }

    return _buildIconAvatar();
  }
}
