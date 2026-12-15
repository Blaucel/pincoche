import 'package:material_ui/material_ui.dart';

import '../../../core/utils/geo_utils.dart';

/// Selector reutilizable de color (por popularidad + personalizado) e icono de vehículo.
class VehicleStylePicker extends StatelessWidget {
  const VehicleStylePicker({
    super.key,
    required this.selectedColorHex,
    required this.selectedIconKey,
    required this.onColorChanged,
    required this.onIconChanged,
  });

  final String selectedColorHex;
  final String selectedIconKey;
  final ValueChanged<String> onColorChanged;
  final ValueChanged<String> onIconChanged;

  bool get _isCustomColor => !GeoUtils.popularVehicleColors.any(
    (c) => c.hex.toUpperCase() == selectedColorHex.toUpperCase(),
  );

  Future<void> _openCustomColorDialog(BuildContext context) async {
    final picked = await showDialog<String>(
      context: context,
      builder: (_) => _CustomColorDialog(
        initialColor: GeoUtils.parseColorHex(selectedColorHex),
        iconKey: selectedIconKey,
      ),
    );
    if (picked != null) {
      onColorChanged(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeColor = GeoUtils.parseColorHex(selectedColorHex);
    final scheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Color',
          style: Theme.of(context).textTheme.labelMedium,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            for (final option in GeoUtils.popularVehicleColors)
              _buildColorSwatch(
                context: context,
                label: option.name,
                color: GeoUtils.parseColorHex(option.hex),
                selected:
                    option.hex.toUpperCase() == selectedColorHex.toUpperCase(),
                onTap: () => onColorChanged(option.hex),
              ),
            Tooltip(
              message: 'Personalizado',
              child: InkWell(
                onTap: () => _openCustomColorDialog(context),
                customBorder: const CircleBorder(),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: _isCustomColor
                        ? null
                        : const SweepGradient(
                            colors: [
                              Color(0xFFEF4444),
                              Color(0xFFF59E0B),
                              Color(0xFF10B981),
                              Color(0xFF3B82F6),
                              Color(0xFF8B5CF6),
                              Color(0xFFEF4444),
                            ],
                          ),
                    color: _isCustomColor ? activeColor : null,
                    border: Border.all(
                      color: _isCustomColor
                          ? scheme.onSurface
                          : scheme.outlineVariant,
                      width: _isCustomColor ? 2.5 : 1,
                    ),
                  ),
                  child: Icon(
                    Icons.colorize_rounded,
                    size: 16,
                    color: _isCustomColor
                        ? GeoUtils.contrastingIconColor(activeColor)
                        : Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          'Icono',
          style: Theme.of(context).textTheme.labelMedium,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: GeoUtils.vehicleIconKeys.map((key) {
            final selected = key == selectedIconKey;
            return Tooltip(
              message: GeoUtils.vehicleIconLabel(key),
              child: InkWell(
                onTap: () => onIconChanged(key),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: selected
                        ? activeColor
                        : scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                    border: selected
                        ? Border.all(color: scheme.onSurface, width: 1.5)
                        : null,
                  ),
                  child: Icon(
                    GeoUtils.vehicleIconData(key),
                    color: selected
                        ? GeoUtils.contrastingIconColor(activeColor)
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildColorSwatch({
    required BuildContext context,
    required String label,
    required Color color,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final needsOutline = GeoUtils.isLightColor(color);
    return Tooltip(
      message: label,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: selected
                ? Border.all(color: scheme.onSurface, width: 2.5)
                : (needsOutline
                    ? Border.all(color: scheme.outline, width: 1)
                    : null),
          ),
          child: selected
              ? Icon(
                  Icons.check_rounded,
                  color: GeoUtils.contrastingIconColor(color),
                  size: 18,
                )
              : null,
        ),
      ),
    );
  }
}

class _CustomColorDialog extends StatefulWidget {
  const _CustomColorDialog({
    required this.initialColor,
    required this.iconKey,
  });

  final Color initialColor;
  final String iconKey;

  @override
  State<_CustomColorDialog> createState() => _CustomColorDialogState();
}

class _CustomColorDialogState extends State<_CustomColorDialog> {
  late HSLColor _hsl;

  @override
  void initState() {
    super.initState();
    _hsl = HSLColor.fromColor(widget.initialColor);
  }

  void _updateFromHsl(HSLColor next) {
    setState(() => _hsl = next);
  }

  void _onHueChanged(double hue) {
    if (_hsl.saturation < 0.15) {
      _updateFromHsl(
        _hsl
            .withHue(hue)
            .withSaturation(0.75)
            .withLightness(_hsl.lightness.clamp(0.28, 0.72)),
      );
      return;
    }
    _updateFromHsl(_hsl.withHue(hue));
  }

  @override
  Widget build(BuildContext context) {
    final currentColor = _hsl.toColor();
    final scheme = Theme.of(context).colorScheme;

    return AlertDialog(
      title: const Text('Color personalizado'),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 280,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: currentColor,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: GeoUtils.isLightColor(currentColor)
                        ? scheme.outline
                        : scheme.onSurface.withValues(alpha: 0.2),
                  ),
                ),
                child: Icon(
                  GeoUtils.vehicleIconData(widget.iconKey),
                  size: 32,
                  color: GeoUtils.contrastingIconColor(currentColor),
                ),
              ),
              const SizedBox(height: 16),
              _gradientSliderRow(
                context: context,
                sliderKey: const Key('custom_color_hue_slider'),
                label: 'Tono',
                value: _hsl.hue,
                min: 0,
                max: 360,
                gradientColors: const [
                  Color(0xFFFF0000),
                  Color(0xFFFFFF00),
                  Color(0xFF00FF00),
                  Color(0xFF00FFFF),
                  Color(0xFF0000FF),
                  Color(0xFFFF00FF),
                  Color(0xFFFF0000),
                ],
                activeColor: currentColor,
                onChanged: _onHueChanged,
              ),
              const SizedBox(height: 10),
              _gradientSliderRow(
                context: context,
                sliderKey: const Key('custom_color_saturation_slider'),
                label: 'Saturación',
                value: _hsl.saturation,
                min: 0,
                max: 1,
                gradientColors: [
                  HSLColor.fromAHSL(1, _hsl.hue, 0.0, _hsl.lightness).toColor(),
                  HSLColor.fromAHSL(1, _hsl.hue, 1.0, _hsl.lightness).toColor(),
                ],
                activeColor: currentColor,
                onChanged: (v) => _updateFromHsl(_hsl.withSaturation(v)),
              ),
              const SizedBox(height: 10),
              _gradientSliderRow(
                context: context,
                sliderKey: const Key('custom_color_lightness_slider'),
                label: 'Brillo',
                value: _hsl.lightness,
                min: 0.08,
                max: 0.96,
                gradientColors: [
                  HSLColor.fromAHSL(1, _hsl.hue, _hsl.saturation, 0.08)
                      .toColor(),
                  HSLColor.fromAHSL(1, _hsl.hue, _hsl.saturation, 0.5)
                      .toColor(),
                  HSLColor.fromAHSL(1, _hsl.hue, _hsl.saturation, 0.96)
                      .toColor(),
                ],
                activeColor: currentColor,
                onChanged: (v) => _updateFromHsl(_hsl.withLightness(v)),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(context).pop(GeoUtils.colorToHex(currentColor)),
          child: const Text('Aplicar'),
        ),
      ],
    );
  }

  Widget _gradientSliderRow({
    required BuildContext context,
    required Key sliderKey,
    required String label,
    required double value,
    required double min,
    required double max,
    required List<Color> gradientColors,
    required Color activeColor,
    required ValueChanged<double> onChanged,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.labelMedium,
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 36,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                height: 18,
                margin: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(9),
                  gradient: LinearGradient(colors: gradientColors),
                  border: Border.all(color: scheme.outlineVariant),
                ),
              ),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: Colors.transparent,
                  inactiveTrackColor: Colors.transparent,
                  trackHeight: 18,
                  thumbColor: Colors.white,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 11,
                    elevation: 3,
                    pressedElevation: 5,
                  ),
                  overlayColor: activeColor.withValues(alpha: 0.25),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 18,
                  ),
                ),
                child: Slider(
                  key: sliderKey,
                  value: value.clamp(min, max),
                  min: min,
                  max: max,
                  onChanged: onChanged,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
