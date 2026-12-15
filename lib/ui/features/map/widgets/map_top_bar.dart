import 'package:material_ui/material_ui.dart';

import '../../../../core/utils/geo_utils.dart';
import '../../../../domain/models/user_avatar.dart';
import '../../../../domain/models/vehicle.dart';
import '../../../core/widgets/user_avatar_widget.dart';

/// Barra flotante superior del mapa: menú lateral, selector visual de vehículos,
/// centrado GPS propio y acceso a cuenta/grupo.
class MapTopBar extends StatelessWidget {
  const MapTopBar({
    super.key,
    required this.vehicles,
    required this.selectedVehicle,
    required this.isListeningRealGps,
    required this.userAvatar,
    required this.userDisplayName,
    this.userGooglePhotoUrl,
    required this.onOpenDrawer,
    required this.onSelectVehicle,
    required this.onCenterMyLocation,
    required this.onOpenUserSheet,
  });

  final List<Vehicle> vehicles;
  final Vehicle? selectedVehicle;
  final bool isListeningRealGps;
  final UserAvatarPreference userAvatar;
  final String userDisplayName;
  final String? userGooglePhotoUrl;
  final VoidCallback onOpenDrawer;
  final ValueChanged<Vehicle> onSelectVehicle;
  final VoidCallback onCenterMyLocation;
  final VoidCallback onOpenUserSheet;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Material(
        elevation: 3,
        borderRadius: BorderRadius.circular(28),
        color: colors.surface.withValues(alpha: 0.96),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            children: [
              IconButton(
                onPressed: onOpenDrawer,
                icon: const Icon(Icons.menu_rounded),
                tooltip: 'Menú',
              ),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: vehicles.map((v) {
                      final active = v.id == selectedVehicle?.id;
                      final carColor = GeoUtils.parseColorHex(v.colorHex);
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Tooltip(
                          message: v.name,
                          child: InkWell(
                            onTap: () => onSelectVehicle(v),
                            customBorder: const CircleBorder(),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              width: active ? 42 : 36,
                              height: active ? 42 : 36,
                              decoration: BoxDecoration(
                                color: carColor,
                                shape: BoxShape.circle,
                                border: active
                                    ? Border.all(
                                        color: colors.onSurface,
                                        width: 2.5,
                                      )
                                    : Border.all(
                                        color: GeoUtils.isLightColor(carColor)
                                            ? colors.outline
                                            : Colors.white,
                                        width: 1.5,
                                      ),
                              ),
                              child: Icon(
                                GeoUtils.vehicleIconData(v.iconKey),
                                color: GeoUtils.contrastingIconColor(carColor),
                                size: active ? 22 : 18,
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
              IconButton(
                onPressed: onCenterMyLocation,
                icon: Icon(
                  Icons.my_location_rounded,
                  color: isListeningRealGps ? colors.primary : colors.onSurface,
                ),
                tooltip: 'Mi ubicación actual',
              ),
              IconButton(
                onPressed: onOpenUserSheet,
                tooltip: 'Cuenta y grupo',
                icon: UserAvatarWidget(
                  preference: userAvatar,
                  displayName: userDisplayName,
                  googlePhotoUrl: userGooglePhotoUrl,
                  radius: 16,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
