import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'map_view_model.dart';

/// Menú de desarrollador para previsualizar y probar todos los modales/avisos
/// sin necesidad de conducir ni alterar aparcamientos reales por defecto.
class DeveloperMenuView extends StatelessWidget {
  const DeveloperMenuView({
    super.key,
    required this.viewModel,
    required this.onShowManualParkDialog,
    required this.onShowLongPressDialog,
    required this.onShowDisclosureDialog,
    required this.onShowUpdateDialog,
    required this.onSimulateSessionDrop,
  });

  final MapViewModel viewModel;
  final VoidCallback onShowManualParkDialog;
  final VoidCallback onShowLongPressDialog;
  final VoidCallback onShowDisclosureDialog;
  final VoidCallback onShowUpdateDialog;
  final Future<void> Function() onSimulateSessionDrop;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Menú de desarrollador')),
      body: ListenableBuilder(
        listenable: viewModel,
        builder: (context, _) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                color: theme.brightness == Brightness.dark
                    ? const Color(0xFF451A03)
                    : const Color(0xFFFEF3C7),
                child: SwitchListTile(
                  secondary: Icon(
                    Icons.shield_outlined,
                    color: theme.brightness == Brightness.dark
                        ? const Color(0xFFFDE68A)
                        : const Color(0xFF92400E),
                  ),
                  title: const Text(
                    'Guardar cambios reales en BD',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(
                    viewModel.persistTestModalsToDb
                        ? 'ACTIVO: confirmar un modal de prueba sí guardará en Supabase.'
                        : 'Desactivado (seguro): los modales se prueban sin alterar tu aparcamiento real.',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  value: viewModel.persistTestModalsToDb,
                  onChanged: viewModel.setPersistTestModalsToDb,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Cada acción usa las coordenadas reales del aparcamiento actual (o tu GPS) y queda marcada como [TEST MODALES] en el registro de logs.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              _DevActionCard(
                icon: Icons.where_to_vote_rounded,
                title: 'Confirmación · 1 vehículo',
                subtitle:
                    'Muestra el banner, lanza notificación Android, centra el mapa y activa el aura parpadeante.',
                buttonLabel: 'Mostrar',
                onPressed: () {
                  Navigator.of(context).pop();
                  unawaited(viewModel.triggerTestSingleVehiclePrompt());
                },
              ),
              _DevActionCard(
                icon: Icons.directions_car_rounded,
                title: 'Confirmación · Varios vehículos',
                subtitle:
                    'Prueba el selector con varios vehículos (añade coches ficticios si solo tienes 1).',
                buttonLabel: 'Mostrar',
                onPressed: () {
                  Navigator.of(context).pop();
                  unawaited(viewModel.triggerTestMultiVehiclePrompt());
                },
              ),
              _DevActionCard(
                icon: Icons.notifications_active_outlined,
                title: 'Aviso «Aparcamiento guardado»',
                subtitle:
                    'Muestra la notificación de guardado automático sin tocar el historial.',
                buttonLabel: 'Mostrar',
                onPressed: () =>
                    unawaited(viewModel.triggerTestAutoParkedNotice()),
              ),
              _DevActionCard(
                icon: Icons.cloud_off_rounded,
                title: 'Aviso «Sin conexión / cola pendiente»',
                subtitle:
                    'Muestra sobre el mapa el banner flotante de cola offline pendiente.',
                buttonLabel: 'Mostrar',
                onPressed: () {
                  Navigator.of(context).pop();
                  unawaited(viewModel.triggerTestOfflineBanner());
                },
              ),
              _DevActionCard(
                icon: Icons.system_update_rounded,
                title: 'Aviso «Nueva versión disponible»',
                subtitle:
                    'Muestra el diálogo opcional de actualización con enlace a GitHub Releases.',
                buttonLabel: 'Mostrar',
                onPressed: () {
                  Navigator.of(context).pop();
                  onShowUpdateDialog();
                },
              ),
              _DevActionCard(
                icon: Icons.add_location_alt_outlined,
                title: 'Opciones de guardado manual',
                subtitle:
                    'Abre la hoja de «Usar mi GPS actual» / «Elegir punto en el mapa».',
                buttonLabel: 'Mostrar',
                onPressed: () {
                  Navigator.of(context).pop();
                  onShowManualParkDialog();
                },
              ),
              _DevActionCard(
                icon: Icons.touch_app_rounded,
                title: 'Confirmación pulsación larga',
                subtitle:
                    'Abre el diálogo «¿Situar vehículo aquí?» sobre la ubicación actual.',
                buttonLabel: 'Mostrar',
                onPressed: () {
                  Navigator.of(context).pop();
                  onShowLongPressDialog();
                },
              ),
              _DevActionCard(
                icon: Icons.privacy_tip_outlined,
                title: 'Divulgación de permisos GPS',
                subtitle:
                    'Muestra el modal explicativo exigido antes de pedir ubicación en segundo plano.',
                buttonLabel: 'Mostrar',
                onPressed: () {
                  Navigator.of(context).pop();
                  onShowDisclosureDialog();
                },
              ),
              _DevActionCard(
                icon: Icons.lock_reset_rounded,
                title: 'Comprobar pérdida de sesión',
                subtitle:
                    'Verifica que una confirmación pendiente y los logs siguen intactos tras clearSession(wipeLocalData: false).',
                buttonLabel: 'Probar',
                onPressed: () => unawaited(onSimulateSessionDrop()),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _DevActionCard extends StatelessWidget {
  const _DevActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.buttonLabel,
    required this.onPressed,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String buttonLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle, style: const TextStyle(fontSize: 12.5)),
        trailing: FilledButton.tonal(
          onPressed: onPressed,
          child: Text(buttonLabel),
        ),
      ),
    );
  }
}
