import 'package:flutter/foundation.dart';

/// Vehículo compartido dentro de un grupo familiar.
@immutable
class Vehicle {
  const Vehicle({
    required this.id,
    required this.groupId,
    required this.name,
    required this.colorHex,
    this.iconKey = 'car',
    required this.createdAt,
  });

  final String id;
  final String groupId;
  final String name;
  final String colorHex;
  final String iconKey;
  final DateTime createdAt;

  factory Vehicle.fromJson(Map<String, dynamic> json) {
    return Vehicle(
      id: json['id'] as String,
      groupId: json['group_id'] as String,
      name: json['name'] as String,
      colorHex: (json['color_hex'] as String?) ?? '#0D9488',
      iconKey: (json['icon_key'] as String?) ?? 'car',
      createdAt: DateTime.parse(json['created_at'] as String),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'group_id': groupId,
    'name': name,
    'color_hex': colorHex,
    'icon_key': iconKey,
    'created_at': createdAt.toIso8601String(),
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Vehicle &&
          other.id == id &&
          other.groupId == groupId &&
          other.name == name &&
          other.colorHex == colorHex &&
          other.iconKey == iconKey &&
          other.createdAt == createdAt;

  @override
  int get hashCode =>
      Object.hash(id, groupId, name, colorHex, iconKey, createdAt);
}

