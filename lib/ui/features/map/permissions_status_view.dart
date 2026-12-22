import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'map_view_model.dart';

/// Pantalla de diagnóstico con el estado de todos los permisos y ajustes necesarios
/// para la detección automática fiable de aparcamientos en segundo plano.
class PermissionsStatusView extends StatefulWidget {
  const PermissionsStatusView({
    super.key,
    required this.viewModel,
    required this.onRequestLocationPermissions,
  });

  final MapViewModel viewModel;
  final Future<void> Function() onRequestLocationPermissions;

  @override
  State<PermissionsStatusView> createState() => _PermissionsStatusViewState();
}

class _PermissionsStatusViewState extends State<PermissionsStatusView>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(widget.viewModel.refreshPermissionsDiagnostics()),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.viewModel.refreshPermissionsDiagnostics());
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Estado de permisos y GPS'),
        actions: [
          IconButton(
            onPressed: () =>
                unawaited(widget.viewModel.refreshPermissionsDiagnostics()),
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Volver a comprobar',
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: widget.viewModel,
        builder: (context, _) {
          final status = widget.viewModel.permissionsStatus;
          final missing = status.missingCriticalCount;
          final allOk = status.allCriticalGranted;

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                color: allOk
                    ? const Color(0xFFDCFCE7)
                    : colors.errorContainer.withValues(alpha: 0.75),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Icon(
                        allOk
                            ? Icons.verified_rounded
                            : Icons.warning_amber_rounded,
                        size: 32,
                        color: allOk
                            ? const Color(0xFF15803D)
                            : colors.error,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              status.isWebOrDemo
                                  ? 'Modo Web / Demo'
                                  : status.isPaused
                                  ? 'Rastreo pausado («De viaje»)'
                                  : allOk
                                  ? 'Todo listo para segundo plano'
                                  : missing == 1
                                  ? 'Falta 1 ajuste recomendado'
                                  : 'Faltan $missing ajustes recomendados',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              status.isWebOrDemo
                                  ? 'El diagnóstico nativo completo solo aplica en Android.'
                                  : allOk
                                  ? 'pinCoche tiene todos los permisos estándar para detectar aparcamientos con la pantalla apagada.'
                                  : 'Revisa los elementos marcados en ámbar/rojo para que Android no detenga la detección.',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _PermissionRow(
                title: 'Ubicación del teléfono (GPS)',
                subtitle: status.locationServiceEnabled
                    ? 'Activada'
                    : 'Desactivada: el móvil no enviará coordenadas',
                granted: status.locationServiceEnabled,
                actionLabel: 'Ajustes GPS',
                onAction: () => unawaited(widget.viewModel.openLocationSettings()),
              ),
              _PermissionRow(
                title: 'Ubicación precisa (exacta)',
                subtitle: status.fineLocationGranted
                    ? 'Concedida (alta precisión)'
                    : status.coarseLocationGranted
                    ? 'Solo aproximada: activa «Usar ubicación precisa»'
                    : 'Denegada',
                granted: status.fineLocationGranted,
                actionLabel: status.fineLocationGranted ? 'Ver' : 'Corregir',
                onAction: () => unawaited(
                  status.fineLocationGranted
                      ? widget.viewModel.openAppBackgroundSettings()
                      : widget.onRequestLocationPermissions(),
                ),
              ),
              _PermissionRow(
                title: 'Ubicación en segundo plano',
                subtitle: status.backgroundLocationGranted
                    ? 'Concedida («Permitir todo el tiempo»)'
                    : 'Pendiente: selecciona «Permitir todo el tiempo»',
                granted: status.backgroundLocationGranted,
                actionLabel: 'Configurar',
                onAction: () => unawaited(
                  status.backgroundLocationGranted
                      ? widget.viewModel.openAppBackgroundSettings()
                      : widget.onRequestLocationPermissions(),
                ),
              ),
              _PermissionRow(
                title: 'Ahorro de batería',
                subtitle: status.ignoringBatteryOptimizations
                    ? 'Sin restricciones de optimización'
                    : 'Limitada: excluye pinCoche para que no se cierre',
                granted: status.ignoringBatteryOptimizations,
                actionLabel: status.ignoringBatteryOptimizations
                    ? 'Info. app'
                    : 'Desactivar',
                onAction: () => unawaited(
                  status.ignoringBatteryOptimizations
                      ? widget.viewModel.openAppBackgroundSettings()
                      : widget.viewModel.requestDisableBatteryOptimization(),
                ),
              ),
              _PermissionRow(
                title: 'Actividad física',
                subtitle: status.activityRecognitionGranted
                    ? 'Concedida (distingue andar y conducir)'
                    : 'Sin conceder: mejora mucho la detección al bajar del coche',
                granted: status.activityRecognitionGranted,
                actionLabel: status.activityRecognitionGranted
                    ? 'Ver'
                    : 'Conceder',
                onAction: () => unawaited(
                  status.activityRecognitionGranted
                      ? widget.viewModel.openAppBackgroundSettings()
                      : widget.onRequestLocationPermissions(),
                ),
              ),
              _PermissionRow(
                title: 'Notificaciones',
                subtitle: status.notificationsGranted
                    ? 'Permitidas (avisos de confirmación)'
                    : 'Desactivadas: no verás la confirmación al aparcar',
                granted: status.notificationsGranted,
                actionLabel: 'Ajustes',
                onAction: () =>
                    unawaited(widget.viewModel.openNotificationSettings()),
              ),
              _PermissionRow(
                title: 'Bluetooth cercano (opcional)',
                subtitle: !status.hasAnyBluetoothBinding
                    ? 'No tienes ningún coche vinculado por Bluetooth'
                    : status.bluetoothConnectGranted
                    ? 'Concedido'
                    : 'Pendiente para detectar conexión con el coche',
                granted:
                    !status.hasAnyBluetoothBinding ||
                    status.bluetoothConnectGranted,
                optional: !status.hasAnyBluetoothBinding,
                actionLabel: 'Ajustes',
                onAction: () =>
                    unawaited(widget.viewModel.openAppBackgroundSettings()),
              ),
              _PermissionRow(
                title: 'Servicio en segundo plano',
                subtitle: status.isPaused
                    ? 'Detenido porque «De viaje (pausado)» está activo'
                    : status.isBackgroundServiceRunning
                    ? 'Activo y vigilando'
                    : 'Detenido ahora mismo',
                granted:
                    status.isPaused ||
                    status.isWebOrDemo ||
                    status.isBackgroundServiceRunning,
                actionLabel: status.isBackgroundServiceRunning
                    ? 'Reiniciar'
                    : 'Iniciar',
                onAction: (!kIsWeb && !status.isWebOrDemo && !status.isPaused)
                    ? () => unawaited(widget.viewModel.restartBackgroundService())
                    : null,
              ),
              const SizedBox(height: 12),
              if (!kIsWeb && !status.isWebOrDemo)
                Card(
                  elevation: 0,
                  color: colors.surfaceContainerHighest.withValues(alpha: 0.65),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Ajuste extra en OnePlus / Xiaomi / Samsung',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Android no permite leer por código si tu fabricante activó «Permitir actividad en segundo plano». Pulsa el botón de abajo → Uso de batería → confirma que esté en «Sin restricciones / Permitir actividad en segundo plano».',
                          style: TextStyle(fontSize: 12.5),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: () => unawaited(
                            widget.viewModel.openAppBackgroundSettings(),
                          ),
                          icon: const Icon(Icons.open_in_new_rounded, size: 18),
                          label: const Text('Abrir info. de pinCoche'),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _PermissionRow extends StatelessWidget {
  const _PermissionRow({
    required this.title,
    required this.subtitle,
    required this.granted,
    this.optional = false,
    required this.actionLabel,
    required this.onAction,
  });

  final String title;
  final String subtitle;
  final bool granted;
  final bool optional;
  final String actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final color = granted
        ? const Color(0xFF15803D)
        : (optional ? const Color(0xFF64748B) : const Color(0xFFB45309));
    final icon = granted
        ? Icons.check_circle_rounded
        : (optional ? Icons.info_outline_rounded : Icons.error_outline_rounded);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(icon, color: color),
        title: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        subtitle: Text(subtitle, style: const TextStyle(fontSize: 12.5)),
        trailing: onAction == null
            ? null
            : TextButton(onPressed: onAction, child: Text(actionLabel)),
      ),
    );
  }
}
