import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/app_config.dart';
import '../../core/widgets/privacy_policy_dialog.dart';
import 'auth_view_model.dart';
import 'google_web_button.dart';

/// Pantalla inicial de acceso seguro mediante OAuth (Google).
class LoginView extends StatelessWidget {
  const LoginView({super.key, required this.viewModel});

  final AuthViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: ListenableBuilder(
          listenable: viewModel,
          builder: (context, _) {
            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(20),
                          child: Image.asset(
                            'resources/icon.png',
                            width: 84,
                            height: 84,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        AppConfig.appName,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Localiza dónde ha quedado aparcado el coche familiar de forma automática y privada.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 32),
                      if (!viewModel.isConfigured)
                        Card(
                          color: colors.errorContainer,
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Falta configurar Supabase',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    color: colors.onErrorContainer,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Ejecuta o compila la app pasando SUPABASE_URL, SUPABASE_ANON_KEY y GOOGLE_WEB_CLIENT_ID con --dart-define.\nConsulta docs/SUPABASE_SETUP.md.',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: colors.onErrorContainer,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      else ...[
                        if (viewModel.errorMessage != null) ...[
                          Card(
                            color: colors.errorContainer,
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Text(
                                viewModel.errorMessage!,
                                style: TextStyle(color: colors.onErrorContainer),
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                        if (viewModel.usesDirectWebGoogleButton) ...[
                          if (viewModel.isLoading)
                            const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                                SizedBox(width: 10),
                                Text('Conectando con Google...'),
                              ],
                            )
                          else
                            buildGoogleWebSignInButton(minimumWidth: 300),
                        ] else
                          FilledButton.icon(
                            onPressed: viewModel.isLoading
                                ? null
                                : viewModel.signInWithGoogle,
                            icon: viewModel.isLoading
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.login_rounded),
                            label: Text(
                              viewModel.isLoading
                                  ? 'Conectando...'
                                  : 'Continuar con Google',
                            ),
                          ),
                      ],
                      if ((kDebugMode && !viewModel.isConfigured) ||
                          AppConfig.demoMode) ...[
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: viewModel.enterDemoMode,
                          icon: const Icon(Icons.visibility_rounded),
                          label: const Text('Entrar en modo vista previa (Demo)'),
                        ),
                      ],
                      const SizedBox(height: 24),
                      Text(
                        'Solo los miembros invitados a tu grupo familiar por QR pueden ver las ubicaciones del vehículo. Sin usuarios anónimos ni rastreo comercial.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Center(
                        child: TextButton(
                          onPressed: () => PrivacyPolicyDialog.show(context),
                          child: const Text('Política de privacidad'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
