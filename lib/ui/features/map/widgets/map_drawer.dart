import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/config/app_config.dart';
import '../../../../domain/models/vehicle.dart';
import '../../../core/widgets/privacy_policy_dialog.dart';

/// Menú lateral con controles de mapa, privacidad GPS, gestión familiar e información de la app.
class MapDrawer extends StatelessWidget {
  const MapDrawer({
    super.key,
    required this.activeGroupName,
    required this.selectedVehicle,
    required this.showHistoryPins,
    required this.isPaused,
    required this.isListeningRealGps,
    this.showDeveloperMenuOption = false,
    this.themeMode = ThemeMode.system,
    this.onThemeModeChanged,
    required this.appVersion,
    this.hasBackgroundPermission = true,
    this.isIgnoringBatteryOptimizations = true,
    this.missingPermissionsCount = 0,
    this.isDemoMode = false,
    required this.onToggleHistoryPins,
    required this.onOpenHistory,
    required this.onRefreshParkings,
    required this.onTogglePrivacyPause,
    required this.onRequestOrEnableGps,
    this.onRequestBatteryOptimization,
    this.onOpenPermissionsStatus,
    this.onOpenAppBackgroundSettings,
    this.onOpenDeveloperMenu,
    required this.onOpenGroupManagement,
    required this.onScanQr,
  });

  final String activeGroupName;
  final Vehicle? selectedVehicle;
  final bool showHistoryPins;
  final bool isPaused;
  final bool isListeningRealGps;
  final bool showDeveloperMenuOption;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode>? onThemeModeChanged;
  final String appVersion;
  final bool hasBackgroundPermission;
  final bool isIgnoringBatteryOptimizations;
  final int missingPermissionsCount;
  final bool isDemoMode;
  final VoidCallback onToggleHistoryPins;
  final VoidCallback onOpenHistory;
  final VoidCallback onRefreshParkings;
  final VoidCallback onTogglePrivacyPause;
  final VoidCallback onRequestOrEnableGps;
  final VoidCallback? onRequestBatteryOptimization;
  final VoidCallback? onOpenPermissionsStatus;
  final VoidCallback? onOpenAppBackgroundSettings;
  final VoidCallback? onOpenDeveloperMenu;
  final VoidCallback onOpenGroupManagement;
  final VoidCallback onScanQr;

  void _showAboutDialog(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    unawaited(
      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.asset(
                  'resources/icon.png',
                  width: 36,
                  height: 36,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppConfig.appName,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'Versión $appVersion',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          content: const Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Desarrollado por ${AppConfig.developerName}'),
              SizedBox(height: 10),
              Text(
                'Localizador familiar de aparcamiento basado en MapLibre, OpenStreetMap y Supabase con historial privado limitado a los últimos 5 estacionamientos.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                PrivacyPolicyDialog.show(context);
              },
              child: const Text('Privacidad'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cerrar'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final selected = selectedVehicle;

    return Drawer(
      child: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    color: colors.primaryContainer.withValues(alpha: 0.45),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.asset(
                                'resources/icon.png',
                                width: 32,
                                height: 32,
                                fit: BoxFit.cover,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              AppConfig.appName,
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          activeGroupName,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
                    child: Text(
                      'MAPA',
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                  ),
                  SwitchListTile(
                    secondary: const Icon(Icons.layers_rounded),
                    title: const Text('Mostrar últimos 5'),
                    value: showHistoryPins,
                    onChanged: (_) => onToggleHistoryPins(),
                  ),
                  if (selected != null)
                    ListTile(
                      leading: const Icon(Icons.history_rounded),
                      title: Text('Historial de ${selected.name}'),
                      onTap: () {
                        Navigator.pop(context);
                        onOpenHistory();
                      },
                    ),
                  ListTile(
                    leading: const Icon(Icons.refresh_rounded),
                    title: const Text('Actualizar aparcamientos'),
                    onTap: () {
                      Navigator.pop(context);
                      onRefreshParkings();
                    },
                  ),
                  const Divider(),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
                    child: Text(
                      'GPS Y PRIVACIDAD',
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                  ),
                  SwitchListTile(
                    secondary: const Icon(Icons.visibility_off_rounded),
                    title: const Text('De viaje (pausado)'),
                    subtitle: const Text(
                      'Pausa la detección automática de aparcamiento',
                    ),
                    value: isPaused,
                    onChanged: (_) => onTogglePrivacyPause(),
                  ),
                  if (!kIsWeb &&
                      !isDemoMode &&
                      !isPaused &&
                      !hasBackgroundPermission)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                      child: Card(
                        color: colors.errorContainer.withValues(alpha: 0.6),
                        elevation: 0,
                        child: ListTile(
                          dense: true,
                          leading: Icon(
                            Icons.warning_amber_rounded,
                            color: colors.error,
                          ),
                          title: const Text(
                            'Permiso en segundo plano pendiente',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: const Text(
                            'Activa "Permitir todo el tiempo" para detectar aparcamientos con la app cerrada.',
                          ),
                          onTap: () {
                            Navigator.pop(context);
                            onRequestOrEnableGps();
                          },
                        ),
                      ),
                    ),
                  if (!kIsWeb &&
                      !isDemoMode &&
                      !isPaused &&
                      !isIgnoringBatteryOptimizations &&
                      onRequestBatteryOptimization != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                      child: Card(
                        color: colors.tertiaryContainer.withValues(alpha: 0.7),
                        elevation: 0,
                        child: ListTile(
                          dense: true,
                          leading: Icon(
                            Icons.battery_saver_rounded,
                            color: colors.onTertiaryContainer,
                          ),
                          title: const Text(
                            'Optimización de batería activa',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: const Text(
                            'Activa "Sin restricciones" para evitar que Android cierre el servicio en segundo plano.',
                          ),
                          onTap: () {
                            Navigator.pop(context);
                            onRequestBatteryOptimization!();
                          },
                        ),
                      ),
                    ),
                  ListTile(
                    leading: const Icon(Icons.gps_fixed_rounded),
                    title: Text(
                      isListeningRealGps
                          ? 'GPS en vivo activo'
                          : 'Activar GPS y permisos',
                    ),
                    onTap: () {
                      Navigator.pop(context);
                      onRequestOrEnableGps();
                    },
                  ),
                  if (onOpenPermissionsStatus != null)
                    ListTile(
                      leading: Icon(
                        missingPermissionsCount == 0
                            ? Icons.verified_user_rounded
                            : Icons.admin_panel_settings_rounded,
                        color: missingPermissionsCount == 0
                            ? const Color(0xFF15803D)
                            : const Color(0xFFB45309),
                      ),
                      title: const Text('Estado de permisos y GPS'),
                      subtitle: Text(
                        missingPermissionsCount == 0
                            ? (isDemoMode || kIsWeb
                                ? 'Modo Web / Demo'
                                : 'Todo configurado correctamente')
                            : '$missingPermissionsCount ajuste(s) pendiente(s)',
                      ),
                      trailing: missingPermissionsCount == 0
                          ? null
                          : Badge(
                              label: Text('$missingPermissionsCount'),
                              backgroundColor: colors.error,
                            ),
                      onTap: () {
                        Navigator.pop(context);
                        onOpenPermissionsStatus!();
                      },
                    ),
                  if (!kIsWeb &&
                      !isDemoMode &&
                      onOpenAppBackgroundSettings != null)
                    ListTile(
                      leading: const Icon(Icons.tune_rounded),
                      title: const Text('Ajustes de segundo plano'),
                      subtitle: const Text(
                        'Permitir uso en segundo plano y batería',
                      ),
                      onTap: () {
                        Navigator.pop(context);
                        onOpenAppBackgroundSettings!();
                      },
                    ),
                  if (showDeveloperMenuOption && onOpenDeveloperMenu != null)
                    ListTile(
                      leading: const Icon(Icons.bug_report_rounded),
                      title: const Text('Menú de desarrollador'),
                      subtitle: const Text('Probar modales y avisos'),
                      onTap: () {
                        Navigator.pop(context);
                        onOpenDeveloperMenu!();
                      },
                    ),
                  if (onThemeModeChanged != null) ...[
                    const Divider(),
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
                      child: Text(
                        'APARIENCIA',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: SegmentedButton<ThemeMode>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(
                            value: ThemeMode.system,
                            icon: Icon(Icons.brightness_auto_rounded, size: 16),
                            label: Text('Auto'),
                          ),
                          ButtonSegment(
                            value: ThemeMode.light,
                            icon: Icon(Icons.light_mode_rounded, size: 16),
                            label: Text('Claro'),
                          ),
                          ButtonSegment(
                            value: ThemeMode.dark,
                            icon: Icon(Icons.dark_mode_rounded, size: 16),
                            label: Text('Oscuro'),
                          ),
                        ],
                        selected: {themeMode},
                        onSelectionChanged: (sel) {
                          if (sel.isNotEmpty) onThemeModeChanged!(sel.first);
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  const Divider(),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
                    child: Text(
                      'GRUPO FAMILIAR',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.group_rounded),
                    title: const Text('Gestionar grupo y vehículos'),
                    onTap: () {
                      Navigator.pop(context);
                      onOpenGroupManagement();
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.qr_code_scanner_rounded),
                    title: const Text('Escanear QR para unirse'),
                    onTap: () {
                      Navigator.pop(context);
                      onScanQr();
                    },
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.asset(
                  'resources/icon.png',
                  width: 28,
                  height: 28,
                  fit: BoxFit.cover,
                ),
              ),
              title: Text(
                '${AppConfig.appName} · v$appVersion',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: const Text(
                'Desarrollado por ${AppConfig.developerName}',
              ),
              trailing: const Icon(Icons.info_outline_rounded, size: 20),
              onTap: () => _showAboutDialog(context),
            ),
          ],
        ),
      ),
    );
  }
}
