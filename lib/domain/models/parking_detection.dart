import 'package:flutter/foundation.dart';

/// Estados de la máquina automática de detección de aparcamiento.
enum ParkingTrackerState {
  idleAway,
  nearVehicle,
  driving,
  parkingCandidate,
}

/// Pista opcional del sensor de reconocimiento de actividad física.
enum MotionHint { unknown, still, walking, inVehicle }

/// Dispositivo Bluetooth clásico vinculado localmente a un vehículo.
@immutable
class BluetoothCarBinding {
  const BluetoothCarBinding({
    required this.address,
    required this.name,
  });

  final String address;
  final String name;

  factory BluetoothCarBinding.fromJson(Map<String, dynamic> json) {
    return BluetoothCarBinding(
      address: ((json['address'] as String?) ?? '').trim(),
      name: ((json['name'] as String?) ?? '').trim(),
    );
  }

  Map<String, dynamic> toJson() => {
    'address': address,
    'name': name,
  };
}

/// Estado en tiempo real de conexiones Bluetooth mantenido por el receptor nativo.
@immutable
class BluetoothRuntimeState {
  const BluetoothRuntimeState({
    this.connectedAddresses = const {},
    this.lastDisconnectedAddress,
    this.lastDisconnectedAt,
  });

  final Set<String> connectedAddresses;
  final String? lastDisconnectedAddress;
  final DateTime? lastDisconnectedAt;
}

/// Instantánea ligera de un vehículo y su último aparcamiento conocido.
@immutable
class VehicleSnapshot {
  const VehicleSnapshot({
    required this.id,
    required this.name,
    required this.colorHex,
    this.iconKey = 'car',
    this.lastLatitude,
    this.lastLongitude,
    this.bluetoothAddress,
    this.bluetoothName,
  });

  final String id;
  final String name;
  final String colorHex;
  final String iconKey;
  final double? lastLatitude;
  final double? lastLongitude;
  final String? bluetoothAddress;
  final String? bluetoothName;

  bool get hasParking => lastLatitude != null && lastLongitude != null;

  VehicleSnapshot copyWith({
    String? bluetoothAddress,
    String? bluetoothName,
  }) {
    return VehicleSnapshot(
      id: id,
      name: name,
      colorHex: colorHex,
      iconKey: iconKey,
      lastLatitude: lastLatitude,
      lastLongitude: lastLongitude,
      bluetoothAddress: bluetoothAddress ?? this.bluetoothAddress,
      bluetoothName: bluetoothName ?? this.bluetoothName,
    );
  }

  factory VehicleSnapshot.fromJson(Map<String, dynamic> json) {
    return VehicleSnapshot(
      id: json['id'] as String,
      name: json['name'] as String,
      colorHex: (json['color_hex'] as String?) ?? '#0D9488',
      iconKey: (json['icon_key'] as String?) ?? 'car',
      lastLatitude: (json['last_latitude'] as num?)?.toDouble(),
      lastLongitude: (json['last_longitude'] as num?)?.toDouble(),
      bluetoothAddress: json['bluetooth_address'] as String?,
      bluetoothName: json['bluetooth_name'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'color_hex': colorHex,
    'icon_key': iconKey,
    'last_latitude': lastLatitude,
    'last_longitude': lastLongitude,
    if (bluetoothAddress != null) 'bluetooth_address': bluetoothAddress,
    if (bluetoothName != null) 'bluetooth_name': bluetoothName,
  };
}

/// Muestra GPS procesada por el motor de detección.
@immutable
class LocationSample {
  const LocationSample({
    required this.latitude,
    required this.longitude,
    required this.speedMps,
    required this.accuracyM,
    required this.timestamp,
  });

  final double latitude;
  final double longitude;
  final double? speedMps;
  final double accuracyM;
  final DateTime timestamp;

  factory LocationSample.fromJson(Map<String, dynamic> json) {
    return LocationSample(
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      speedMps: (json['speed_mps'] as num?)?.toDouble(),
      accuracyM: (json['accuracy_m'] as num).toDouble(),
      timestamp: DateTime.parse(json['timestamp'] as String),
    );
  }

  Map<String, dynamic> toJson() => {
    'latitude': latitude,
    'longitude': longitude,
    'speed_mps': speedMps,
    'accuracy_m': accuracyM,
    'timestamp': timestamp.toIso8601String(),
  };
}

/// Confirmación pendiente cuando había varios coches en la misma zona al arrancar.
@immutable
class PendingParkingConfirmation {
  const PendingParkingConfirmation({
    required this.id,
    required this.latitude,
    required this.longitude,
    required this.accuracyM,
    required this.parkedAt,
    required this.candidateVehicles,
    this.addressLabel,
    this.locationNote,
    this.tripStartedAt,
    this.isTest = false,
  });

  static const Duration maxAge = Duration(hours: 3);

  final String id;
  final double latitude;
  final double longitude;
  final double accuracyM;
  final DateTime parkedAt;
  final List<VehicleSnapshot> candidateVehicles;
  final String? addressLabel;
  final String? locationNote;
  final DateTime? tripStartedAt;
  final bool isTest;

  bool get isSingleVehicle => candidateVehicles.length == 1;

  String get promptTitle => isSingleVehicle
      ? 'Se va a establecer un nuevo aparcamiento'
      : '¿Qué vehículo acabas de aparcar?';

  String get formattedTimeLabel {
    final local = parkedAt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  bool isExpired({DateTime? now}) {
    final ref = (now ?? DateTime.now().toUtc()).toUtc();
    return ref.difference(parkedAt.toUtc()) > maxAge;
  }

  PendingParkingConfirmation copyWith({
    double? latitude,
    double? longitude,
    double? accuracyM,
    String? addressLabel,
    String? locationNote,
    List<VehicleSnapshot>? candidateVehicles,
    DateTime? tripStartedAt,
    bool? isTest,
  }) {
    return PendingParkingConfirmation(
      id: id,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      accuracyM: accuracyM ?? this.accuracyM,
      parkedAt: parkedAt,
      candidateVehicles: candidateVehicles ?? this.candidateVehicles,
      addressLabel: addressLabel ?? this.addressLabel,
      locationNote: locationNote ?? this.locationNote,
      tripStartedAt: tripStartedAt ?? this.tripStartedAt,
      isTest: isTest ?? this.isTest,
    );
  }

  factory PendingParkingConfirmation.fromJson(Map<String, dynamic> json) {
    final rawCandidates = (json['candidate_vehicles'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    final rawTripStart = json['trip_started_at'] as String?;
    return PendingParkingConfirmation(
      id: json['id'] as String,
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      accuracyM: (json['accuracy_m'] as num).toDouble(),
      parkedAt: DateTime.parse(json['parked_at'] as String),
      candidateVehicles: rawCandidates.map(VehicleSnapshot.fromJson).toList(),
      addressLabel: json['address_label'] as String?,
      locationNote: json['location_note'] as String?,
      tripStartedAt:
          rawTripStart == null ? null : DateTime.parse(rawTripStart),
      isTest: (json['is_test'] as bool?) ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'latitude': latitude,
    'longitude': longitude,
    'accuracy_m': accuracyM,
    'parked_at': parkedAt.toIso8601String(),
    'candidate_vehicles': candidateVehicles.map((v) => v.toJson()).toList(),
    if (addressLabel != null) 'address_label': addressLabel,
    if (locationNote != null) 'location_note': locationNote,
    if (tripStartedAt != null)
      'trip_started_at': tripStartedAt!.toUtc().toIso8601String(),
    if (isTest) 'is_test': true,
  };
}

/// Aparcamiento pendiente de subir a Supabase cuando no hay conexión.
@immutable
class PendingParkingUpload {
  const PendingParkingUpload({
    required this.id,
    required this.vehicleId,
    required this.vehicleName,
    required this.latitude,
    required this.longitude,
    this.accuracyM,
    this.source = 'auto',
    required this.parkedAt,
  });

  final String id;
  final String vehicleId;
  final String vehicleName;
  final double latitude;
  final double longitude;
  final double? accuracyM;
  final String source;
  final DateTime parkedAt;

  factory PendingParkingUpload.fromJson(Map<String, dynamic> json) {
    return PendingParkingUpload(
      id: json['id'] as String,
      vehicleId: json['vehicle_id'] as String,
      vehicleName: (json['vehicle_name'] as String?) ?? 'Vehículo',
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      accuracyM: (json['accuracy_m'] as num?)?.toDouble(),
      source: (json['source'] as String?) ?? 'auto',
      parkedAt: DateTime.parse(json['parked_at'] as String),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'vehicle_id': vehicleId,
    'vehicle_name': vehicleName,
    'latitude': latitude,
    'longitude': longitude,
    'accuracy_m': accuracyM,
    'source': source,
    'parked_at': parkedAt.toUtc().toIso8601String(),
  };
}

/// Resultado emitido por el motor tras procesar una muestra GPS.
sealed class TrackerEffect {
  const TrackerEffect();
}

class TrackerNoEffect extends TrackerEffect {
  const TrackerNoEffect();
}

class TrackerAutoParkedEffect extends TrackerEffect {
  const TrackerAutoParkedEffect({
    required this.vehicleId,
    required this.vehicleName,
    required this.latitude,
    required this.longitude,
    required this.accuracyM,
    required this.parkedAt,
  });

  final String vehicleId;
  final String vehicleName;
  final double latitude;
  final double longitude;
  final double accuracyM;
  final DateTime parkedAt;
}

class TrackerAmbiguousParkEffect extends TrackerEffect {
  const TrackerAmbiguousParkEffect(this.confirmation);

  final PendingParkingConfirmation confirmation;
}

/// Emitido si el usuario reanuda la marcha (p. ej. tras un semáforo/parada
/// larga) antes de que caduque la ventana de confirmación sin haberla tocado.
class TrackerResumeTripEffect extends TrackerEffect {
  const TrackerResumeTripEffect();
}

