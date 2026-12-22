import 'package:material_ui/material_ui.dart';

/// Aviso flotante discreto cuando hay aparcamientos guardados en cola offline
/// pendientes de sincronizar con Supabase.
class OfflineQueueBanner extends StatelessWidget {
  const OfflineQueueBanner({
    super.key,
    required this.pendingCount,
    this.isTest = false,
    required this.onRetry,
    this.onDismiss,
  });

  final int pendingCount;
  final bool isTest;
  final VoidCallback onRetry;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark
        ? const Color(0xFF451A03)
        : const Color(0xFFFEF3C7);
    final fgColor = isDark
        ? const Color(0xFFFDE68A)
        : const Color(0xFF92400E);
    final message = pendingCount == 1
        ? 'Sin conexión · 1 aparcamiento pendiente de subir'
        : 'Sin conexión · $pendingCount aparcamientos pendientes de subir';

    return Semantics(
      liveRegion: true,
      label: message,
      child: Material(
        elevation: 2,
        borderRadius: BorderRadius.circular(14),
        color: bgColor,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Icon(Icons.cloud_off_rounded, size: 18, color: fgColor),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      message,
                      style: TextStyle(
                        color: fgColor,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (isTest)
                      Text(
                        'PRUEBA DE MODAL · Se reintentará al recuperar red',
                        style: TextStyle(
                          color: fgColor.withValues(alpha: 0.85),
                          fontSize: 11,
                        ),
                      ),
                  ],
                ),
              ),
              TextButton(
                onPressed: onRetry,
                style: TextButton.styleFrom(
                  foregroundColor: fgColor,
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('Reintentar'),
              ),
              if (onDismiss != null)
                IconButton(
                  onPressed: onDismiss,
                  icon: Icon(Icons.close, size: 18, color: fgColor),
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Ocultar aviso',
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
