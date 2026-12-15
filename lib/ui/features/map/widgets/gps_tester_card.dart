import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../domain/models/parking_detection.dart';

/// Tarjeta de diagnóstico y simulación GPS disponible en depuración o modo Demo.
class GpsTesterCard extends StatelessWidget {
  const GpsTesterCard({
    super.key,
    required this.detectorState,
    required this.position,
    required this.currentSpeedKmh,
    required this.isListeningRealGps,
    required this.isSimulatingDrive,
    required this.isDemoMode,
    required this.onClose,
    required this.onToggleRealGps,
    required this.onSimulateDrive,
    required this.onSimulateMultiVehicle,
  });

  final ParkingTrackerState detectorState;
  final Position? position;
  final double? currentSpeedKmh;
  final bool isListeningRealGps;
  final bool isSimulatingDrive;
  final bool isDemoMode;
  final VoidCallback onClose;
  final VoidCallback onToggleRealGps;
  final VoidCallback onSimulateDrive;
  final VoidCallback onSimulateMultiVehicle;

  String _stateLabel(ParkingTrackerState state) {
    return switch (state) {
      ParkingTrackerState.idleAway => 'EN ESPERA',
      ParkingTrackerState.nearVehicle => 'CERCA DEL COCHE',
      ParkingTrackerState.driving => 'CONDUCIENDO',
      ParkingTrackerState.parkingCandidate => 'CONFIRMANDO PARADA',
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final pos = position;
    final speed = currentSpeedKmh;

    return Card(
      elevation: 3,
      color: colors.surface.withValues(alpha: 0.96),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.satellite_alt_rounded,
                  size: 18,
                  color: colors.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Motor: ${_stateLabel(detectorState)}',
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: onClose,
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ),
            Text(
              pos == null
                  ? 'Sin señal GPS aún. Pulsa «Activar GPS real» o usa «Simular trayecto».'
                  : 'GPS: ${pos.latitude.toStringAsFixed(5)}, ${pos.longitude.toStringAsFixed(5)} '
                      '· ${(speed ?? 0).toStringAsFixed(1)} km/h (±${pos.accuracy.round()} m)',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  onPressed: onToggleRealGps,
                  icon: Icon(
                    isListeningRealGps
                        ? Icons.stop_rounded
                        : Icons.gps_fixed_rounded,
                    size: 16,
                  ),
                  label: Text(
                    isListeningRealGps ? 'Detener GPS' : 'Activar GPS real',
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: isSimulatingDrive ? null : onSimulateDrive,
                  icon: const Icon(Icons.route_rounded, size: 16),
                  label: Text(
                    isSimulatingDrive ? 'Simulando...' : 'Simular trayecto',
                  ),
                ),
                if (isDemoMode)
                  FilledButton.tonalIcon(
                    onPressed: onSimulateMultiVehicle,
                    icon: const Icon(Icons.directions_car_rounded, size: 16),
                    label: const Text('Simular 2 coches'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
