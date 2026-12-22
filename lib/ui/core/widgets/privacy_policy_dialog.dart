import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/config/app_config.dart';

/// Diálogo legible dentro de la app con el resumen de privacidad de pinCoche
/// y enlace al documento completo `PRIVACY.md` en GitHub.
class PrivacyPolicyDialog extends StatelessWidget {
  const PrivacyPolicyDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const PrivacyPolicyDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      icon: const Icon(Icons.privacy_tip_outlined, size: 32),
      title: const Text('Política de privacidad'),
      content: const SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '• Solo se guarda la coordenada final de aparcamiento asociada al vehículo (máximo los últimos 5 estacionamientos).',
            ),
            SizedBox(height: 8),
            Text(
              '• Tu recorrido en tiempo real se procesa únicamente en tu dispositivo; nunca se envía ni se comparte.',
            ),
            SizedBox(height: 8),
            Text(
              '• Solo los miembros invitados por QR a tu grupo familiar pueden ver los aparcamientos. Sin anuncios ni usuarios anónimos.',
            ),
            SizedBox(height: 8),
            Text(
              '• Durante la fase alfa, los registros de diagnóstico se guardan en tu espacio privado de Supabase (visible solo para ti).',
            ),
            SizedBox(height: 8),
            Text(
              '• Puedes eliminar tu cuenta y todos tus datos en cualquier momento desde tu avatar → «Eliminar cuenta y datos».',
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            final uri = Uri.parse(AppConfig.privacyPolicyUrl);
            try {
              await launchUrl(uri, mode: LaunchMode.externalApplication);
            } catch (_) {}
          },
          child: const Text('Ver completa'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }
}
