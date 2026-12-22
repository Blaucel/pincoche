import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/config/app_config.dart';

/// Diálogo opcional para avisar de una nueva versión publicada en GitHub Releases.
class UpdateAvailableDialog extends StatelessWidget {
  const UpdateAvailableDialog({
    super.key,
    required this.currentVersion,
    required this.latestVersion,
    this.notes,
    this.isTest = false,
  });

  final String currentVersion;
  final String latestVersion;
  final String? notes;
  final bool isTest;

  static Future<void> show(
    BuildContext context, {
    required String currentVersion,
    required String latestVersion,
    String? notes,
    bool isTest = false,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => UpdateAvailableDialog(
        currentVersion: currentVersion,
        latestVersion: latestVersion,
        notes: notes,
        isTest: isTest,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      icon: Icon(
        Icons.system_update_rounded,
        size: 36,
        color: theme.colorScheme.primary,
      ),
      title: const Text('Nueva versión disponible'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isTest)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text(
                  'PRUEBA DE MODAL',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF92400E),
                  ),
                ),
              ),
            Text(
              'Tienes instalada la v$currentVersion y ya está disponible la v$latestVersion de ${AppConfig.appName}.',
            ),
            if (notes != null && notes!.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'Novedades:',
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(notes!, style: theme.textTheme.bodySmall),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Más tarde'),
        ),
        FilledButton.icon(
          onPressed: () async {
            Navigator.of(context).pop();
            final uri = Uri.parse(AppConfig.githubReleasesUrl);
            try {
              await launchUrl(uri, mode: LaunchMode.externalApplication);
            } catch (_) {}
          },
          icon: const Icon(Icons.open_in_new_rounded, size: 18),
          label: const Text('Ver descarga'),
        ),
      ],
    );
  }
}
