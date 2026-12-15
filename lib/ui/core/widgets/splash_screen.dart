import 'package:material_ui/material_ui.dart';

import '../../../core/config/app_config.dart';

/// Pantalla inicial de carga con la identidad visual de pinCoche.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key, this.showProgress = true});

  static const Color brandBlue = Color(0xFF0584C7);

  final bool showProgress;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: brandBlue,
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                AppConfig.appName,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 38,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 12),
              Image.asset(
                'resources/icon.png',
                width: 172,
                height: 172,
                fit: BoxFit.contain,
              ),
              if (showProgress) ...[
                const SizedBox(height: 36),
                const SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.6,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white70),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
