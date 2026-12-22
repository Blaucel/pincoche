import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/auth_service.dart';

/// Repositorio de autenticación y sesión actual.
class AuthRepository {
  AuthRepository({required this._authService});

  final AuthService _authService;

  bool get usesDirectWebGoogleButton => _authService.usesDirectWebGoogleButton;

  User? get currentUser => _authService.currentUser;

  Stream<AuthState> get authStateChanges => _authService.authStateChanges;

  Stream<Object> get webSignInErrors => _authService.webSignInErrors;

  Stream<bool> get webSignInBusy => _authService.webSignInBusy;

  Future<void> initializeWebGoogleSignIn() =>
      _authService.initializeWebGoogleSignIn();

  Future<void> signInWithGoogle() async {
    await _authService.signInWithGoogle();
  }

  Future<void> signOut() async {
    await _authService.signOut();
  }

  Future<void> deleteMyAccount() async {
    await _authService.deleteMyAccount();
  }

  void dispose() {
    _authService.dispose();
  }
}
