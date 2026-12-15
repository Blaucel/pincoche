import 'package:material_ui/material_ui.dart';

import '../../../../core/utils/geo_utils.dart';
import '../../../../domain/models/walking_route.dart';
import '../walking_steps_sheet.dart';

/// Tarjeta inferior mostrada mientras hay una ruta peatonal activa hacia el vehículo.
class ActiveRouteCard extends StatelessWidget {
  const ActiveRouteCard({
    super.key,
    required this.route,
    required this.onClose,
    required this.onShowSteps,
    required this.onFocusRoute,
  });

  final WalkingRoute route;
  final VoidCallback onClose;
  final VoidCallback onShowSteps;
  final VoidCallback onFocusRoute;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final nextStep = route.steps.firstWhere(
      (s) => s.maneuverType != 'arrive',
      orElse: () => route.steps.isNotEmpty
          ? route.steps.first
          : RouteStep(
              instruction: 'Dirígete hacia ${route.vehicleName}',
              distanceMeters: route.distanceMeters,
              durationSeconds: route.durationSeconds,
              maneuverType: 'depart',
              location: route.origin,
            ),
    );

    return Card(
      elevation: 5,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: colors.primaryContainer,
                  child: Icon(
                    Icons.directions_walk_rounded,
                    color: colors.onPrimaryContainer,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Cómo llegar a ${route.vehicleName}',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        '${GeoUtils.formatDistance(route.distanceMeters)} · '
                        '${route.estimatedMinutes} min a pie'
                        '${route.isFallbackStraightLine ? ' (línea directa)' : ''}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: onClose,
                  icon: const Icon(Icons.close_rounded),
                  tooltip: 'Cerrar ruta',
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(
                    walkingManeuverIcon(
                      nextStep.maneuverType,
                      nextStep.maneuverModifier,
                    ),
                    size: 20,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      nextStep.instruction,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  if (nextStep.distanceMeters >= 5) ...[
                    const SizedBox(width: 8),
                    Text(
                      GeoUtils.formatDistance(nextStep.distanceMeters),
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onShowSteps,
                    icon: const Icon(Icons.format_list_numbered_rounded),
                    label: Text('Ver pasos (${route.steps.length})'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: onFocusRoute,
                    icon: const Icon(Icons.zoom_out_map_rounded),
                    label: const Text('Centrar ruta'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
