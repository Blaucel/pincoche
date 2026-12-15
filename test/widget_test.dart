import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pincoche/data/repositories/auth_repository.dart';
import 'package:pincoche/data/services/auth_service.dart';
import 'package:pincoche/ui/core/widgets/splash_screen.dart';
import 'package:pincoche/ui/features/auth/auth_view_model.dart';
import 'package:pincoche/ui/features/auth/login_view.dart';

void main() {
  testWidgets('LoginView muestra configuración pendiente y acceso demo en debug', (
    WidgetTester tester,
  ) async {
    final vm = AuthViewModel(
      authRepository: AuthRepository(authService: AuthService()),
    );
    addTearDown(vm.dispose);

    await tester.pumpWidget(
      MaterialApp(home: LoginView(viewModel: vm)),
    );

    expect(find.text('pinCoche'), findsOneWidget);
    expect(find.text('Falta configurar Supabase'), findsOneWidget);
    expect(find.text('Entrar en modo vista previa (Demo)'), findsOneWidget);

    await tester.tap(find.text('Entrar en modo vista previa (Demo)'));
    await tester.pump();
    expect(vm.isSignedIn, isTrue);
    expect(vm.isDemoMode, isTrue);
  });

  testWidgets('SplashScreen muestra fondo azul, nombre pinCoche e icono', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: SplashScreen()));

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, const Color(0xFF0584C7));
    expect(find.text('pinCoche'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });
}
