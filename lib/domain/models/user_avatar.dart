import 'package:material_ui/material_ui.dart';

/// Origen visual del avatar del usuario en la app.
enum UserAvatarMode {
  googlePhoto('google_photo'),
  customIcon('custom_icon'),
  customPhoto('custom_photo');

  const UserAvatarMode(this.value);
  final String value;

  static UserAvatarMode fromString(String? raw) {
    return switch (raw) {
      'custom_icon' => UserAvatarMode.customIcon,
      'custom_photo' => UserAvatarMode.customPhoto,
      _ => UserAvatarMode.googlePhoto,
    };
  }
}

/// Catálogo de iconos y colores para personalizar el avatar local del usuario.
class UserAvatarCatalog {
  const UserAvatarCatalog._();

  static const List<String> iconKeys = [
    'person',
    'face',
    'star',
    'bolt',
    'helmet',
    'car',
    'pets',
    'favorite',
  ];

  static const List<String> colorHexOptions = [
    '#0584C7',
    '#0D9488',
    '#2563EB',
    '#7C3AED',
    '#DC2626',
    '#EA580C',
    '#16A34A',
    '#111827',
  ];

  static IconData iconData(String key) {
    return switch (key) {
      'face' => Icons.face_rounded,
      'star' => Icons.star_rounded,
      'bolt' => Icons.bolt_rounded,
      'helmet' => Icons.sports_motorsports_rounded,
      'car' => Icons.directions_car_rounded,
      'pets' => Icons.pets_rounded,
      'favorite' => Icons.favorite_rounded,
      _ => Icons.person_rounded,
    };
  }

  static String iconLabel(String key) {
    return switch (key) {
      'face' => 'Cara',
      'star' => 'Estrella',
      'bolt' => 'Rayo',
      'helmet' => 'Piloto',
      'car' => 'Coche',
      'pets' => 'Mascota',
      'favorite' => 'Corazón',
      _ => 'Persona',
    };
  }
}

/// Preferencia persistida localmente del avatar del usuario (foto de Google, icono o foto local).
@immutable
class UserAvatarPreference {
  const UserAvatarPreference({
    this.mode = UserAvatarMode.googlePhoto,
    this.iconKey = 'person',
    this.colorHex = '#0584C7',
    this.photoBase64,
  });

  final UserAvatarMode mode;
  final String iconKey;
  final String colorHex;
  final String? photoBase64;

  UserAvatarPreference copyWith({
    UserAvatarMode? mode,
    String? iconKey,
    String? colorHex,
    String? photoBase64,
    bool clearPhoto = false,
  }) {
    return UserAvatarPreference(
      mode: mode ?? this.mode,
      iconKey: iconKey ?? this.iconKey,
      colorHex: colorHex ?? this.colorHex,
      photoBase64: clearPhoto ? null : (photoBase64 ?? this.photoBase64),
    );
  }

  factory UserAvatarPreference.fromJson(Map<String, dynamic> json) {
    final mode = UserAvatarMode.fromString(json['mode'] as String?);
    final rawIcon = (json['icon_key'] as String?) ?? 'person';
    final iconKey = UserAvatarCatalog.iconKeys.contains(rawIcon)
        ? rawIcon
        : 'person';
    final rawColor = (json['color_hex'] as String?) ?? '#0584C7';
    final rawPhoto = json['photo_base64'] as String?;
    return UserAvatarPreference(
      mode: mode,
      iconKey: iconKey,
      colorHex: rawColor,
      photoBase64:
          (rawPhoto != null && rawPhoto.isNotEmpty) ? rawPhoto : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'mode': mode.value,
    'icon_key': iconKey,
    'color_hex': colorHex,
    'photo_base64': photoBase64,
  };
}
