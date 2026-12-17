import 'package:material_ui/material_ui.dart';

import '../../../core/utils/geo_utils.dart';

/// Renderiza un vehículo de 2 capas: carrocería teñida con [bodyColor]
/// y capa fija de ruedas, ventanillas y detalles por encima.
class VehicleIconWidget extends StatelessWidget {
  const VehicleIconWidget({
    super.key,
    required this.iconKey,
    required this.bodyColor,
    this.size = 24,
  });

  final String iconKey;
  final Color bodyColor;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallbackIcon = GeoUtils.vehicleIconData(iconKey);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            GeoUtils.vehicleBodyAsset(iconKey),
            color: bodyColor,
            colorBlendMode: BlendMode.srcIn,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, _, _) => Icon(
              fallbackIcon,
              color: bodyColor,
              size: size * 0.86,
            ),
          ),
          Image.asset(
            GeoUtils.vehicleDetailsAsset(iconKey),
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

/// Insignia circular neutra que resalta tanto colores oscuros como claros
/// con borde del color del vehículo (o contraste si es muy claro/seleccionado).
class VehicleAvatarBadge extends StatelessWidget {
  const VehicleAvatarBadge({
    super.key,
    required this.iconKey,
    required this.carColor,
    this.size = 38,
    this.isSelected = false,
    this.showSelectionBorder = true,
  });

  final String iconKey;
  final Color carColor;
  final double size;
  final bool isSelected;
  final bool showSelectionBorder;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isLight = GeoUtils.isLightColor(carColor);
    final fillColor = isLight ? const Color(0xFFE2E8F0) : const Color(0xFFF8FAFC);
    final borderColor = isSelected && showSelectionBorder
        ? colors.onSurface
        : (isLight ? const Color(0xFF475569) : carColor);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.13),
      decoration: BoxDecoration(
        color: fillColor,
        shape: BoxShape.circle,
        border: Border.all(
          color: borderColor,
          width: isSelected && showSelectionBorder ? 2.5 : 1.8,
        ),
      ),
      child: VehicleIconWidget(
        iconKey: iconKey,
        bodyColor: carColor,
        size: size * 0.74,
      ),
    );
  }
}
