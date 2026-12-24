import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/app_config.dart';
import '../../../core/utils/error_formatter.dart';
import '../../../data/repositories/auth_repository.dart';
import '../../../data/services/tracking_storage_service.dart';

/// ViewModel de autenticación y estado global de sesión.
class AuthViewModel extends ChangeNotifier {
  AuthViewModel({
    required this._authRepository,
    this._storage,
  }) {
    _user = _authRepository.currentUser;
    _subscription = _authRepository.authStateChanges.listen(
      (state) {
        final prevUser = _user;
        _user = state.session?.user;
        unawaited(_logAuthEvent(state.event, state.session, prevUser));
        notifyListeners();
      },
      onError: (Object error) {
        unawaited(
          _storage?.appendDebugLog(
            'Auth (ui): error en flujo de sesión (${error.runtimeType}: $error).',
          ),
        );
      },
    );
    _webErrorSub = _authRepository.webSignInErrors.listen((error) {
      _errorMessage = ErrorFormatter.friendlyMessage(
        error,
        fallback: 'No se pudo iniciar sesión con Google.',
      );
      _isLoading = false;
      notifyListeners();
    });
    _webBusySub = _authRepository.webSignInBusy.listen((busy) {
      _isLoading = busy;
      if (busy) {
        _errorMessage = null;
      }
      notifyListeners();
    });
    if (usesDirectWebGoogleButton) {
      unawaited(_authRepository.initializeWebGoogleSignIn());
    }
  }

  final AuthRepository _authRepository;
  final TrackingStorageService? _storage;
  StreamSubscription<AuthState>? _subscription;
  StreamSubscription<Object>? _webErrorSub;
  StreamSubscription<bool>? _webBusySub;

  Future<void> _logAuthEvent(
    AuthChangeEvent event,
    Session? session,
    User? previousUser,
  ) async {
    final store = _storage;
    if (store == null) return;
    final exp = session?.expiresAt;
    final expLabel = exp == null
        ? 'sin_sesion'
        : 'expira en ~${(exp - (DateTime.now().millisecondsSinceEpoch ~/ 1000)) ~/ 60} min';
    final detail = switch (event) {
      AuthChangeEvent.initialSession =>
        session != null
            ? 'sesión inicial restaurada ($expLabel)'
            : 'sin sesión guardada al arrancar',
      AuthChangeEvent.signedIn =>
        previousUser == null
            ? 'inicio de sesión completado ($expLabel)'
            : 'sesión renovada/confirmada ($expLabel)',
      AuthChangeEvent.signedOut =>
        _lastSignOutWasExplicit
            ? 'cierre de sesión explícito por usuario'
            : 'SESIÓN CERRADA AUTOMÁTICAMENTE (involuntario/expirada)',
      AuthChangeEvent.tokenRefreshed => 'token de sesión renovado ($expLabel)',
      AuthChangeEvent.userUpdated => 'perfil de usuario actualizado',
      _ => event.name,
    };
    try {
      await store.appendDebugLog('Auth (ui): $detail.');
    } catch (_) {}
  }

  User? _user;
  User? get user => _user;

  bool _isDemoSignedIn = AppConfig.demoMode;
  bool get isDemoMode => _isDemoSignedIn || AppConfig.demoMode;

  bool get isConfigured => AppConfig.isSupabaseConfigured;
  bool get usesDirectWebGoogleButton =>
      _authRepository.usesDirectWebGoogleButton;
  bool get isSignedIn => _user != null || _isDemoSignedIn;
  String get currentUserId => _user?.id ?? 'demo-user-1';

  String get userDisplayName {
    final meta = _user?.userMetadata;
    final fullName = (meta?['full_name'] as String?)?.trim();
    if (fullName != null && fullName.isNotEmpty) return fullName;
    final name = (meta?['name'] as String?)?.trim();
    if (name != null && name.isNotEmpty) return name;
    final email = _user?.email?.trim();
    if (email != null && email.isNotEmpty) return email;
    return 'Elena (Demo)';
  }

  String? get userGooglePhotoUrl {
    final meta = _user?.userMetadata;
    final avatar = (meta?['avatar_url'] as String?)?.trim();
    if (avatar != null && avatar.startsWith('https://')) return avatar;
    final picture = (meta?['picture'] as String?)?.trim();
    if (picture != null && picture.startsWith('https://')) return picture;
    return null;
  }

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  bool _lastSignOutWasExplicit = false;
  bool get lastSignOutWasExplicit => _lastSignOutWasExplicit;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  void enterDemoMode() {
    if (!kDebugMode && !AppConfig.demoMode) return;
    _lastSignOutWasExplicit = false;
    _isDemoSignedIn = true;
    _errorMessage = null;
    notifyListeners();
  }

  Future<void> signInWithGoogle() async {
    _isLoading = true;
    _errorMessage = null;
    _lastSignOutWasExplicit = false;
    notifyListeners();

    try {
      await _authRepository.signInWithGoogle();
      _user = _authRepository.currentUser;
      try {
        await _storage?.appendDebugLog('Auth (ui): login con Google iniciado correctamente.');
      } catch (_) {}
    } catch (e) {
      _errorMessage = ErrorFormatter.friendlyMessage(
        e,
        fallback: 'No se pudo iniciar sesión con Google.',
      );
      try {
        await _storage?.appendDebugLog('Auth (ui): error al iniciar sesión con Google ($e).');
      } catch (_) {}
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> signOut() async {
    _lastSignOutWasExplicit = true;
    if (_isDemoSignedIn) {
      _isDemoSignedIn = false;
      _errorMessage = null;
      notifyListeners();
      return;
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _authRepository.signOut();
      _user = null;
    } catch (e) {
      _errorMessage = ErrorFormatter.friendlyMessage(
        e,
        fallback: 'Error al cerrar sesión.',
      );
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> deleteAccount() async {
    _lastSignOutWasExplicit = true;
    if (_isDemoSignedIn) {
      _isDemoSignedIn = false;
      _errorMessage = null;
      notifyListeners();
      return true;
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _authRepository.deleteMyAccount();
      _user = null;
      return true;
    } catch (e) {
      _lastSignOutWasExplicit = false;
      _errorMessage = ErrorFormatter.friendlyMessage(
        e,
        fallback: 'No se pudo eliminar la cuenta. Reinténtalo en unos segundos.',
      );
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    unawaited(_webErrorSub?.cancel());
    unawaited(_webBusySub?.cancel());
    _authRepository.dispose();
    super.dispose();
  }
}
