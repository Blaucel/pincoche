import 'package:material_ui/material_ui.dart';

import '../../../domain/models/parking_detection.dart';
import '../../../core/utils/geo_utils.dart';
import '../../core/widgets/vehicle_icon_widget.dart';

/// Tarjeta/banner de confirmación cuando finaliza un trayecto (1 o varios vehículos candidatos).
class ParkingDisambiguationBanner extends StatelessWidget {
  const ParkingDisambiguationBanner({
    super.key,
    required this.confirmation,
    required this.onSelectVehicle,
    required this.onDismiss,
    this.onFocusLocation,
    this.onAdjustLocation,
  });

  final PendingParkingConfirmation confirmation;
  final void Function(String vehicleId) onSelectVehicle;
  final VoidCallback onDismiss;
  final VoidCallback? onFocusLocation;
  final VoidCallback? onAdjustLocation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final subtitle = confirmation.isSingleVehicle
        ? 'Confirma si aparcaste este vehículo o descarta si ibas en autobús o con otra persona.'
        : 'Había ${confirmation.candidateVehicles.length} vehículos en el punto de partida. Selecciona cuál has conducido:';
    final address = confirmation.addressLabel?.trim();
    final baseLocation = address != null && address.isNotEmpty
        ? 'Cerca de $address'
        : '${confirmation.latitude.toStringAsFixed(5)}, ${confirmation.longitude.toStringAsFixed(5)}';
    final locationText =
        'A las ${confirmation.formattedTimeLabel} · $baseLocation';
    final note = confirmation.locationNote?.trim();

    return Card(
      elevation: 6,
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.primary.withValues(alpha: 0.35)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.where_to_vote_rounded, color: colors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (confirmation.isTest)
                        Container(
                          margin: const EdgeInsets.only(bottom: 4),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF59E0B).withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: const Text(
                            'PRUEBA DE MODAL',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF92400E),
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                      Text(
                        confirmation.promptTitle,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: colors.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: onDismiss,
                  icon: Icon(Icons.close, color: colors.onSurfaceVariant),
                  tooltip: 'Descartar',
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: colors.primaryContainer.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.place_rounded,
                        size: 18,
                        color: colors.primary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          locationText,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: colors.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (note != null && note.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      note,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (onFocusLocation != null || onAdjustLocation != null) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        if (onFocusLocation != null)
                          TextButton.icon(
                            onPressed: onFocusLocation,
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                            ),
                            icon: const Icon(
                              Icons.center_focus_strong_rounded,
                              size: 16,
                            ),
                            label: const Text('Centrar'),
                          ),
                        if (onAdjustLocation != null)
                          TextButton.icon(
                            onPressed: onAdjustLocation,
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                            ),
                            icon: const Icon(
                              Icons.edit_location_alt_outlined,
                              size: 16,
                            ),
                            label: const Text('Ajustar punto'),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < confirmation.candidateVehicles.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  _VehicleConfirmButton(
                    vehicle: confirmation.candidateVehicles[i],
                    isSingle: confirmation.isSingleVehicle,
                    onPressed: () =>
                        onSelectVehicle(confirmation.candidateVehicles[i].id),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 6),
            Center(
              child: TextButton.icon(
                key: const Key('dismiss_pending_parking_button'),
                onPressed: onDismiss,
                style: TextButton.styleFrom(
                  foregroundColor: colors.onSurfaceVariant,
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.not_interested_rounded, size: 16),
                label: const Text('No he cogido ningún vehículo'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VehicleConfirmButton extends StatelessWidget {
  const _VehicleConfirmButton({
    required this.vehicle,
    required this.isSingle,
    required this.onPressed,
  });

  final VehicleSnapshot vehicle;
  final bool isSingle;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final carColor = GeoUtils.parseColorHex(vehicle.colorHex);
    return FilledButton.icon(
      key: Key('confirm_vehicle_button_${vehicle.id}'),
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: colors.primary,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(50),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      icon: VehicleAvatarBadge(
        iconKey: vehicle.iconKey,
        carColor: carColor,
        size: 28,
        showSelectionBorder: false,
      ),
      label: Text(isSingle ? 'Confirmar: ${vehicle.name}' : vehicle.name),
    );
  }
}
