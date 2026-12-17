import 'package:material_ui/material_ui.dart';

import '../../../core/utils/geo_utils.dart';
import '../../../domain/models/parking_detection.dart';
import '../../core/widgets/vehicle_icon_widget.dart';

/// Tarjeta/banner de confirmación cuando finaliza un trayecto (1 o varios vehículos candidatos).
class ParkingDisambiguationBanner extends StatelessWidget {
  const ParkingDisambiguationBanner({
    super.key,
    required this.confirmation,
    required this.onSelectVehicle,
    required this.onDismiss,
  });

  final PendingParkingConfirmation confirmation;
  final void Function(String vehicleId) onSelectVehicle;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final subtitle = confirmation.isSingleVehicle
        ? 'Confirma si aparcaste este coche o descarta si ibas en autobús o con otra persona.'
        : 'Había ${confirmation.candidateVehicles.length} vehículos en el punto de partida. Selecciona cuál has conducido:';
    final address = confirmation.addressLabel?.trim();
    final baseLocation = address != null && address.isNotEmpty
        ? 'Cerca de $address'
        : '${confirmation.latitude.toStringAsFixed(5)}, ${confirmation.longitude.toStringAsFixed(5)}';
    final locationText =
        'A las ${confirmation.formattedTimeLabel} · $baseLocation';
    final note = confirmation.locationNote?.trim();

    return Card(
      color: colors.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.help_outline_rounded, color: colors.onPrimaryContainer),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    confirmation.promptTitle,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: onDismiss,
                  icon: Icon(Icons.close, color: colors.onPrimaryContainer),
                  tooltip: 'Descartar',
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onPrimaryContainer.withValues(alpha: 0.9),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(
                  Icons.place_rounded,
                  size: 16,
                  color: colors.onPrimaryContainer,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    locationText,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: colors.onPrimaryContainer,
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
                  color: colors.onPrimaryContainer.withValues(alpha: 0.8),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: confirmation.candidateVehicles.map((v) {
                final bg = GeoUtils.parseColorHex(v.colorHex);
                final fg = GeoUtils.contrastingIconColor(bg);
                return FilledButton.icon(
                  onPressed: () => onSelectVehicle(v.id),
                  style: FilledButton.styleFrom(
                    backgroundColor: bg,
                    foregroundColor: fg,
                    side: GeoUtils.isLightColor(bg)
                        ? BorderSide(color: colors.outline)
                        : null,
                  ),
                  icon: VehicleAvatarBadge(
                    iconKey: v.iconKey,
                    carColor: bg,
                    size: 24,
                    showSelectionBorder: false,
                  ),
                  label: Text(v.name),
                );
              }).toList(),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: onDismiss,
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.onPrimaryContainer,
                side: BorderSide(
                  color: colors.onPrimaryContainer.withValues(alpha: 0.45),
                ),
              ),
              icon: const Icon(Icons.not_interested_rounded, size: 18),
              label: const Text('No he cogido ningún vehículo'),
            ),
          ],
        ),
      ),
    );
  }
}
