import 'package:material_ui/material_ui.dart';

import '../../../core/utils/geo_utils.dart';
import '../../../domain/models/parking_location.dart';
import '../../../domain/models/vehicle.dart';
import '../../core/widgets/vehicle_icon_widget.dart';

/// Tarjeta inferior de detalle rápido y acción principal para el vehículo activo.
class VehicleBottomCard extends StatelessWidget {
  const VehicleBottomCard({
    super.key,
    required this.selected,
    required this.latest,
    required this.parkedTimeLabel,
    required this.distanceMeters,
    required this.isBusy,
    required this.isCalculatingRoute,
    required this.onFocusVehicle,
    required this.onOpenHistory,
    required this.onManualPark,
    required this.onStartRoute,
    this.onAddVehicle,
  });

  final Vehicle? selected;
  final ParkingLocation? latest;
  final String? parkedTimeLabel;
  final double? distanceMeters;
  final bool isBusy;
  final bool isCalculatingRoute;
  final VoidCallback? onFocusVehicle;
  final VoidCallback? onOpenHistory;
  final VoidCallback? onManualPark;
  final VoidCallback? onStartRoute;
  final VoidCallback? onAddVehicle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final vehicle = selected;
    final hasParking = latest != null;
    final showFirstFixButton = vehicle != null && !hasParking;

    return Card(
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Tooltip(
                    message: vehicle != null
                        ? 'Centrar en ${vehicle.name}'
                        : '',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: vehicle == null ? null : onFocusVehicle,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 2,
                          horizontal: 2,
                        ),
                        child: Row(
                          children: [
                            if (vehicle != null) ...[
                              _buildVehicleAvatar(colors, vehicle),
                              const SizedBox(width: 10),
                            ],
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    vehicle?.name ?? 'Sin vehículos en el grupo',
                                    style:
                                        theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Text(
                                    vehicle == null
                                        ? 'Añade un vehículo para empezar a registrar aparcamientos'
                                        : !hasParking
                                        ? 'Sin aparcamiento registrado todavía'
                                        : '${parkedTimeLabel ?? ''}'
                                            '${distanceMeters != null ? ' · a ${GeoUtils.formatDistance(distanceMeters!)}' : ''}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (vehicle != null && hasParking)
                  IconButton(
                    onPressed: isBusy ? null : onManualPark,
                    icon: const Icon(Icons.add_location_alt_outlined),
                    tooltip: 'Guardar ubicación manualmente',
                  ),
                if (vehicle != null)
                  IconButton(
                    onPressed: onOpenHistory,
                    icon: const Icon(Icons.history_rounded),
                    tooltip: 'Últimos 5 y logs',
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (vehicle == null)
              FilledButton.icon(
                onPressed: onAddVehicle,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Añadir vehículo'),
              )
            else if (showFirstFixButton)
              FilledButton.icon(
                onPressed: isBusy ? null : onManualPark,
                icon: isBusy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.add_location_alt_rounded),
                label: Text(
                  isBusy ? 'Guardando...' : 'Fijar primera ubicación',
                ),
              )
            else
              FilledButton.icon(
                onPressed:
                    !hasParking || isCalculatingRoute ? null : onStartRoute,
                icon: isCalculatingRoute
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.directions_walk_rounded),
                label: Text(
                  isCalculatingRoute ? 'Calculando...' : 'Cómo llegar',
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildVehicleAvatar(ColorScheme colors, Vehicle vehicle) {
    final bg = GeoUtils.parseColorHex(vehicle.colorHex);
    return VehicleAvatarBadge(
      iconKey: vehicle.iconKey,
      carColor: bg,
      size: 40,
      showSelectionBorder: false,
    );
  }
}
