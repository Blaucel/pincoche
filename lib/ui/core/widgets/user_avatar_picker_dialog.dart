import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../../core/utils/geo_utils.dart';
import '../../../data/services/local_photo_picker.dart';
import '../../../domain/models/user_avatar.dart';
import 'user_avatar_widget.dart';

/// Diálogo para elegir el avatar personal: foto de Google, icono + color o foto del dispositivo.
class UserAvatarPickerDialog extends StatefulWidget {
  const UserAvatarPickerDialog({
    super.key,
    required this.initialPreference,
    required this.displayName,
    this.googlePhotoUrl,
    this.onPickPhotoBytes,
  });

  final UserAvatarPreference initialPreference;
  final String displayName;
  final String? googlePhotoUrl;
  final Future<Uint8List?> Function()? onPickPhotoBytes;

  @override
  State<UserAvatarPickerDialog> createState() => _UserAvatarPickerDialogState();
}

class _UserAvatarPickerDialogState extends State<UserAvatarPickerDialog> {
  static const int _maxPhotoBytes = 350 * 1024;

  late UserAvatarPreference _draft;
  bool _isPickingPhoto = false;
  String? _error;

  bool get _hasGooglePhoto =>
      widget.googlePhotoUrl != null &&
      widget.googlePhotoUrl!.startsWith('https://');

  @override
  void initState() {
    super.initState();
    _draft = widget.initialPreference;
    if (_draft.mode == UserAvatarMode.googlePhoto && !_hasGooglePhoto) {
      _draft = _draft.copyWith(mode: UserAvatarMode.customIcon);
    }
  }

  Future<void> _pickLocalPhoto() async {
    if (_isPickingPhoto) return;
    setState(() {
      _isPickingPhoto = true;
      _error = null;
    });
    try {
      final picker = widget.onPickPhotoBytes ?? pickLocalAvatarPhotoBytes;
      final bytes = await picker();
      if (!mounted) return;
      if (bytes == null || bytes.isEmpty) {
        setState(() => _isPickingPhoto = false);
        return;
      }
      if (bytes.length > _maxPhotoBytes) {
        setState(() {
          _isPickingPhoto = false;
          _error = 'La imagen supera 350 KB tras optimizarse. Prueba con otra.';
        });
        return;
      }
      setState(() {
        _isPickingPhoto = false;
        _draft = _draft.copyWith(
          mode: UserAvatarMode.customPhoto,
          photoBase64: base64Encode(bytes),
        );
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isPickingPhoto = false;
        _error = 'No se pudo cargar la foto seleccionada.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return AlertDialog(
      title: const Text('Personalizar perfil'),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 320,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: UserAvatarWidget(
                  preference: _draft,
                  displayName: widget.displayName,
                  googlePhotoUrl: widget.googlePhotoUrl,
                  radius: 40,
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  ChoiceChip(
                    avatar: const Icon(Icons.account_circle_outlined, size: 18),
                    label: const Text('Google'),
                    selected: _draft.mode == UserAvatarMode.googlePhoto,
                    onSelected: _hasGooglePhoto
                        ? (_) => setState(() {
                              _error = null;
                              _draft = _draft.copyWith(
                                mode: UserAvatarMode.googlePhoto,
                              );
                            })
                        : null,
                  ),
                  ChoiceChip(
                    avatar: const Icon(Icons.palette_outlined, size: 18),
                    label: const Text('Icono'),
                    selected: _draft.mode == UserAvatarMode.customIcon,
                    onSelected: (_) => setState(() {
                      _error = null;
                      _draft = _draft.copyWith(mode: UserAvatarMode.customIcon);
                    }),
                  ),
                  ChoiceChip(
                    avatar: const Icon(Icons.photo_library_outlined, size: 18),
                    label: const Text('Foto local'),
                    selected: _draft.mode == UserAvatarMode.customPhoto,
                    onSelected: (_) {
                      setState(() {
                        _error = null;
                        _draft = _draft.copyWith(
                          mode: UserAvatarMode.customPhoto,
                        );
                      });
                      if (_draft.photoBase64 == null) {
                        unawaited(_pickLocalPhoto());
                      }
                    },
                  ),
                ],
              ),
              if (!_hasGooglePhoto) ...[
                const SizedBox(height: 8),
                Text(
                  'La foto de Google estará disponible cuando inicies sesión con una cuenta de Google con imagen pública.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
              if (_draft.mode == UserAvatarMode.customIcon) ...[
                const SizedBox(height: 16),
                Text('Color', style: theme.textTheme.labelMedium),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: UserAvatarCatalog.colorHexOptions.map((hex) {
                    final color = GeoUtils.parseColorHex(hex);
                    final selected =
                        hex.toUpperCase() == _draft.colorHex.toUpperCase();
                    return InkWell(
                      onTap: () =>
                          setState(() => _draft = _draft.copyWith(colorHex: hex)),
                      customBorder: const CircleBorder(),
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                          border: selected
                              ? Border.all(color: colors.onSurface, width: 2.5)
                              : null,
                        ),
                        child: selected
                            ? Icon(
                                Icons.check_rounded,
                                size: 16,
                                color: GeoUtils.contrastingIconColor(color),
                              )
                            : null,
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                Text('Icono', style: theme.textTheme.labelMedium),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: UserAvatarCatalog.iconKeys.map((key) {
                    final selected = key == _draft.iconKey;
                    final bg = GeoUtils.parseColorHex(_draft.colorHex);
                    return Tooltip(
                      message: UserAvatarCatalog.iconLabel(key),
                      child: InkWell(
                        onTap: () => setState(
                          () => _draft = _draft.copyWith(iconKey: key),
                        ),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: selected
                                ? bg
                                : colors.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(12),
                            border: selected
                                ? Border.all(color: colors.onSurface, width: 1.5)
                                : null,
                          ),
                          child: Icon(
                            UserAvatarCatalog.iconData(key),
                            color: selected
                                ? GeoUtils.contrastingIconColor(bg)
                                : colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
              if (_draft.mode == UserAvatarMode.customPhoto) ...[
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: _isPickingPhoto ? null : _pickLocalPhoto,
                  icon: _isPickingPhoto
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.upload_rounded),
                  label: Text(
                    _draft.photoBase64 == null
                        ? 'Elegir foto del dispositivo'
                        : 'Cambiar foto del dispositivo',
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Se guarda únicamente en este dispositivo.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.error,
                  ),
                ),
              ],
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
          onPressed: () => Navigator.of(context).pop(_draft),
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}
