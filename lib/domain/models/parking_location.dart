import 'package:flutter/foundation.dart';

/// Origen del registro de estacionamiento.
enum ParkingSource {
  auto('auto'),
  manual('manual');

  const ParkingSource(this.value);
  final String value;

  static ParkingSource fromString(String raw) {
    return raw == 'manual' ? ParkingSource.manual : ParkingSource.auto;
  }
}

/// Coordenada de estacionamiento vinculada exclusivamente a un `vehicleId`.
@immutable
class ParkingLocation {
  const ParkingLocation({
    required this.id,
    required this.vehicleId,
    required this.latitude,
    required this.longitude,
    required this.accuracyM,
    required this.source,
    required this.parkedAt,
  });

  final String id;
  final String vehicleId;
  final double latitude;
  final double longitude;
  final double? accuracyM;
  final ParkingSource source;
  final DateTime parkedAt;

  factory ParkingLocation.fromJson(Map<String, dynamic> json) {
    return ParkingLocation(
      id: json['id'] as String,
      vehicleId: json['vehicle_id'] as String,
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      accuracyM: (json['accuracy_m'] as num?)?.toDouble(),
      source: ParkingSource.fromString((json['source'] as String?) ?? 'auto'),
      parkedAt: DateTime.parse(json['parked_at'] as String),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'vehicle_id': vehicleId,
    'latitude': latitude,
    'longitude': longitude,
    'accuracy_m': accuracyM,
    'source': source.value,
    'parked_at': parkedAt.toIso8601String(),
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ParkingLocation &&
          other.id == id &&
          other.vehicleId == vehicleId &&
          other.latitude == latitude &&
          other.longitude == longitude &&
          other.accuracyM == accuracyM &&
          other.source == source &&
          other.parkedAt == parkedAt;

  @override
  int get hashCode => Object.hash(
    id,
    vehicleId,
    latitude,
    longitude,
    accuracyM,
    source,
    parkedAt,
  );
}

