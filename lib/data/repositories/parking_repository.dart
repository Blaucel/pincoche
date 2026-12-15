import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/models/parking_location.dart';
import '../services/supabase_service.dart';

/// Repositorio para consultar, registrar y escuchar los últimos 5 estacionamientos.
class ParkingRepository {
  /// Obtiene hasta los últimos 5 estacionamientos por cada vehículo indicado.
  Future<Map<String, List<ParkingLocation>>> fetchRecentParkings(
    List<String> vehicleIds,
  ) async {
    if (vehicleIds.isEmpty) return const {};

    final rows = await SupabaseService.client
        .from('parking_locations')
        .select()
        .inFilter('vehicle_id', vehicleIds)
        .order('parked_at', ascending: false);

    final result = <String, List<ParkingLocation>>{
      for (final id in vehicleIds) id: <ParkingLocation>[],
    };

    for (final row in (rows as List<dynamic>).cast<Map<String, dynamic>>()) {
      final loc = ParkingLocation.fromJson(row);
      final list = result[loc.vehicleId];
      if (list != null && list.length < 5) {
        list.add(loc);
      }
    }
    return result;
  }

  Future<ParkingLocation> recordParking({
    required String vehicleId,
    required double latitude,
    required double longitude,
    double? accuracyM,
    ParkingSource source = ParkingSource.manual,
    DateTime? parkedAt,
  }) async {
    final row = await SupabaseService.client
        .from('parking_locations')
        .insert({
          'vehicle_id': vehicleId,
          'latitude': latitude,
          'longitude': longitude,
          'accuracy_m': accuracyM,
          'source': source.value,
          if (parkedAt != null) 'parked_at': parkedAt.toUtc().toIso8601String(),
        })
        .select()
        .single();

    return ParkingLocation.fromJson(row);
  }

  /// Suscripción Realtime a nuevos estacionamientos y cambios de vehículos.
  RealtimeChannel? subscribeToParkingUpdates({
    required void Function() onChanged,
  }) {
    final channel = SupabaseService.client.channel('pincoche_parking_sync');
    channel
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'parking_locations',
          callback: (_) => onChanged(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'vehicles',
          callback: (_) => onChanged(),
        )
        .subscribe();
    return channel;
  }

  Future<void> unsubscribe(RealtimeChannel? channel) async {
    if (channel == null) return;
    await SupabaseService.client.removeChannel(channel);
  }
}

