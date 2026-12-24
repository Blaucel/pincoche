import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/app_config.dart';
import 'supabase_service.dart';

/// Servicio de autenticación OAuth con Google conectado a Supabase Auth.
class AuthService {
  bool _googleInitialized = false;
  Future<void>? _googleInitFuture;
  StreamSubscription<GoogleSignInAuthenticationEvent>? _webAuthSub;
  bool _webSigningIn = false;

  final StreamController<Object> _webSignInErrorController =
      StreamController<Object>.broadcast();
  final StreamController<bool> _webSignInBusyController =
      StreamController<bool>.broadcast();

  bool get usesDirectWebGoogleButton =>
      kIsWeb &&
      AppConfig.isSupabaseConfigured &&
      AppConfig.googleWebClientId.isNotEmpty;

  Stream<Object> get webSignInErrors => _webSignInErrorController.stream;
  Stream<bool> get webSignInBusy => _webSignInBusyController.stream;

  Future<void> _ensureGoogleInitialized() async {
    _googleInitFuture ??= _initGoogleInternal();
    await _googleInitFuture;
  }

  Future<void> _initGoogleInternal() async {
    if (kIsWeb) {
      await GoogleSignIn.instance.initialize(
        clientId: AppConfig.googleWebClientId,
      );
    } else {
      await GoogleSignIn.instance.initialize(
        serverClientId: AppConfig.googleWebClientId.isEmpty
            ? null
            : AppConfig.googleWebClientId,
      );
    }
    _googleInitialized = true;
  }

  User? get currentUser =>
      SupabaseService.isReady ? SupabaseService.client.auth.currentUser : null;

  Stream<AuthState> get authStateChanges => SupabaseService.isReady
      ? SupabaseService.client.auth.onAuthStateChange
      : const Stream<AuthState>.empty();

  /// Inicializa Google Identity Services en Web y enlaza eventos de acceso con Supabase.
  Future<void> initializeWebGoogleSignIn() async {
    if (!usesDirectWebGoogleButton) return;
    try {
      await _ensureGoogleInitialized();
    } catch (e) {
      if (!_webSignInErrorController.isClosed) {
        _webSignInErrorController.add(e);
      }
      return;
    }
    _webAuthSub ??= GoogleSignIn.instance.authenticationEvents.listen(
      (event) async {
        if (event is! GoogleSignInAuthenticationEventSignIn) return;
        if (_webSigningIn ||
            !SupabaseService.isReady ||
            SupabaseService.client.auth.currentUser != null) {
          return;
        }
        final idToken = event.user.authentication.idToken;
        if (idToken == null || idToken.isEmpty) {
          _webSignInErrorController.add(
            StateError('No se recibió idToken de Google.'),
          );
          return;
        }
        _webSigningIn = true;
        _webSignInBusyController.add(true);
        try {
          await SupabaseService.client.auth.signInWithIdToken(
            provider: OAuthProvider.google,
            idToken: idToken,
          );
        } catch (e) {
          _webSignInErrorController.add(e);
        } finally {
          _webSigningIn = false;
          if (!_webSignInBusyController.isClosed) {
            _webSignInBusyController.add(false);
          }
        }
      },
      onError: (Object error) {
        if (!_webSignInErrorController.isClosed) {
          _webSignInErrorController.add(error);
        }
      },
    );
  }

  Future<void> signInWithGoogle() async {
    if (!SupabaseService.isReady) {
      throw StateError(
        'Supabase no está configurado. Pasa SUPABASE_URL y SUPABASE_ANON_KEY con --dart-define.',
      );
    }

    if (kIsWeb) {
      if (usesDirectWebGoogleButton) {
        await initializeWebGoogleSignIn();
        return;
      }
      await SupabaseService.client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: Uri.base.origin,
      );
      return;
    }

    await _ensureGoogleInitialized();
    final account = await GoogleSignIn.instance.authenticate();
    final idToken = account.authentication.idToken;
    if (idToken == null || idToken.isEmpty) {
      throw StateError(
        'No se recibió idToken de Google. Verifica GOOGLE_WEB_CLIENT_ID.',
      );
    }

    await SupabaseService.client.auth.signInWithIdToken(
      provider: OAuthProvider.google,
      idToken: idToken,
    );
  }

  Future<void> signOut() async {
    if (kIsWeb) {
      if (_googleInitialized) {
        try {
          await GoogleSignIn.instance.signOut();
        } catch (_) {}
      }
    } else {
      try {
        await _ensureGoogleInitialized();
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
    }
    if (SupabaseService.isReady) {
      SupabaseService.setExplicitSignOutInProgress(true);
      try {
        await SupabaseService.client.auth.signOut();
      } finally {
        SupabaseService.setExplicitSignOutInProgress(false);
      }
    }
  }

  Future<void> deleteMyAccount() async {
    if (!SupabaseService.isReady) {
      throw StateError('Supabase no está configurado.');
    }
    await SupabaseService.client.rpc('delete_my_account');
    await signOut();
  }

  void dispose() {
    unawaited(_webAuthSub?.cancel());
    _webAuthSub = null;
    unawaited(_webSignInErrorController.close());
    unawaited(_webSignInBusyController.close());
  }
}
