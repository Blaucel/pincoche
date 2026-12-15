import 'package:material_ui/material_ui.dart';

import '../../../core/utils/geo_utils.dart';
import '../../../domain/models/walking_route.dart';

/// Devuelve un icono direccional acorde al tipo y modificador de maniobra OSRM.
IconData walkingManeuverIcon(String type, String? modifier) {
  if (type == 'arrive') return Icons.flag_rounded;
  if (type == 'depart') return Icons.directions_walk_rounded;
  if (type == 'roundabout' || type == 'rotary') {
    return Icons.roundabout_right_rounded;
  }
  return switch (modifier) {
    'left' => Icons.turn_left_rounded,
    'right' => Icons.turn_right_rounded,
    'slight left' => Icons.turn_slight_left_rounded,
    'slight right' => Icons.turn_slight_right_rounded,
    'sharp left' => Icons.turn_sharp_left_rounded,
    'sharp right' => Icons.turn_sharp_right_rounded,
    'uturn' => Icons.u_turn_left_rounded,
    _ => Icons.straight_rounded,
  };
}

/// Hoja modal con el detalle paso a paso de la ruta peatonal dentro de la app.
class WalkingStepsSheet extends StatelessWidget {
  const WalkingStepsSheet({
    super.key,
    required this.route,
    required this.onFocusPoint,
  });

  final WalkingRoute route;
  final void Function(RoutePoint point) onFocusPoint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return SafeArea(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.55,
        minChildSize: 0.35,
        maxChildSize: 0.88,
        builder: (context, scrollController) {
          return Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: colors.primaryContainer,
                      child: Icon(
                        Icons.directions_walk_rounded,
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Ruta a pie · ${route.vehicleName}',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            '${GeoUtils.formatDistance(route.distanceMeters)} · '
                            '${route.estimatedMinutes} min a pie'
                            '${route.isFallbackStraightLine ? ' · Línea directa' : ''}',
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
              const Divider(height: 1),
              Expanded(
                child: ListView.separated(
                  controller: scrollController,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: route.steps.length,
                  separatorBuilder: (_, _) => const Divider(height: 1, indent: 72),
                  itemBuilder: (context, index) {
                    final step = route.steps[index];
                    return ListTile(
                      leading: CircleAvatar(
                        radius: 18,
                        backgroundColor: step.maneuverType == 'arrive'
                            ? colors.primaryContainer
                            : colors.surfaceContainerHighest,
                        child: Icon(
                          walkingManeuverIcon(
                            step.maneuverType,
                            step.maneuverModifier,
                          ),
                          size: 20,
                          color: step.maneuverType == 'arrive'
                              ? colors.onPrimaryContainer
                              : colors.onSurfaceVariant,
                        ),
                      ),
                      title: Text(step.instruction),
                      subtitle: Text(
                        step.distanceMeters >= 5
                            ? GeoUtils.formatDistance(step.distanceMeters)
                            : 'Destino',
                      ),
                      trailing: const Icon(Icons.my_location_rounded, size: 18),
                      onTap: () {
                        Navigator.of(context).pop();
                        onFocusPoint(step.location);
                      },
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
