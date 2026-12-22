import 'package:material_ui/material_ui.dart';

import '../../../../domain/models/user_avatar.dart';
import '../../../core/widgets/user_avatar_widget.dart';

/// Hoja modal inferior con datos de cuenta, personalización de avatar, acceso al grupo familiar y cierre de sesión.
class UserAccountSheet extends StatelessWidget {
  const UserAccountSheet({
    super.key,
    required this.userDisplayName,
    required this.activeGroupName,
    required this.isDemoMode,
    required this.userAvatar,
    this.userGooglePhotoUrl,
    required this.onCustomizeAvatar,
    required this.onOpenGroupManagement,
    required this.onScanQr,
    required this.onSignOut,
    this.onDeleteAccount,
  });

  final String userDisplayName;
  final String activeGroupName;
  final bool isDemoMode;
  final UserAvatarPreference userAvatar;
  final String? userGooglePhotoUrl;
  final VoidCallback onCustomizeAvatar;
  final VoidCallback onOpenGroupManagement;
  final VoidCallback onScanQr;
  final VoidCallback onSignOut;
  final VoidCallback? onDeleteAccount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                InkWell(
                  onTap: () {
                    Navigator.pop(context);
                    onCustomizeAvatar();
                  },
                  customBorder: const CircleBorder(),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      UserAvatarWidget(
                        preference: userAvatar,
                        displayName: userDisplayName,
                        googlePhotoUrl: userGooglePhotoUrl,
                        radius: 26,
                      ),
                      Positioned(
                        right: -2,
                        bottom: -2,
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: colors.primary,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: colors.surface,
                              width: 1.5,
                            ),
                          ),
                          child: Icon(
                            Icons.edit_rounded,
                            size: 12,
                            color: colors.onPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        userDisplayName,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'Grupo: $activeGroupName'
                        '${isDemoMode ? ' · Vista Demo' : ''}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            ListTile(
              leading: const Icon(Icons.face_retouching_natural_rounded),
              title: const Text('Personalizar foto o icono'),
              onTap: () {
                Navigator.pop(context);
                onCustomizeAvatar();
              },
            ),
            ListTile(
              leading: const Icon(Icons.group_rounded),
              title: const Text('Grupo familiar, vehículos y QR'),
              onTap: () {
                Navigator.pop(context);
                onOpenGroupManagement();
              },
            ),
            ListTile(
              leading: const Icon(Icons.qr_code_scanner_rounded),
              title: const Text('Escanear QR para unirse a un grupo'),
              onTap: () {
                Navigator.pop(context);
                onScanQr();
              },
            ),
            const Divider(),
            ListTile(
              leading: Icon(Icons.logout_rounded, color: colors.error),
              title: Text(
                'Cerrar sesión',
                style: TextStyle(color: colors.error),
              ),
              onTap: () {
                Navigator.pop(context);
                onSignOut();
              },
            ),
            if (onDeleteAccount != null)
              ListTile(
                leading: Icon(
                  Icons.delete_forever_rounded,
                  color: colors.error.withValues(alpha: 0.85),
                ),
                title: Text(
                  'Eliminar cuenta y datos',
                  style: TextStyle(
                    color: colors.error.withValues(alpha: 0.9),
                    fontSize: 13.5,
                  ),
                ),
                onTap: () {
                  Navigator.pop(context);
                  onDeleteAccount!();
                },
              ),
          ],
        ),
      ),
    );
  }
}
