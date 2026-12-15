import 'package:google_sign_in_web/web_only.dart' as web;
import 'package:material_ui/material_ui.dart';

/// Botón oficial de Google Identity Services en Web para obtener `idToken`
/// directo sin pasar por la pantalla de redirección `*.supabase.co`.
Widget buildGoogleWebSignInButton({double minimumWidth = 300}) {
  return SizedBox(
    height: 48,
    child: Center(
      child: web.renderButton(
        configuration: web.GSIButtonConfiguration(
          type: web.GSIButtonType.standard,
          theme: web.GSIButtonTheme.filledBlue,
          size: web.GSIButtonSize.large,
          text: web.GSIButtonText.continueWith,
          shape: web.GSIButtonShape.pill,
          logoAlignment: web.GSIButtonLogoAlignment.left,
          minimumWidth: minimumWidth,
          locale: 'es',
        ),
      ),
    ),
  );
}
