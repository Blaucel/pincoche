import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'core/config/app_config.dart';
import 'core/utils/global_error_handler.dart';
import 'data/repositories/auth_repository.dart';
import 'data/repositories/demo_repositories.dart';
import 'data/repositories/group_repository.dart';
import 'data/repositories/parking_repository.dart';
import 'data/services/auth_service.dart';
import 'data/services/device_bridge_service.dart';
import 'data/services/notification_service.dart';
import 'data/services/supabase_service.dart';
import 'data/services/tracking_storage_service.dart';
import 'domain/models/user_avatar.dart';
import 'features/tracking/background_tracking_service.dart';
import 'ui/core/theme/app_theme.dart';
import 'ui/core/widgets/splash_screen.dart';
import 'ui/features/auth/auth_view_model.dart';
import 'ui/features/auth/login_view.dart';
import 'ui/features/group/group_management_view.dart';
import 'ui/features/group/group_onboarding_view.dart';
import 'ui/features/group/group_view_model.dart';
import 'ui/features/group/qr_scanner_view.dart';
import 'ui/features/map/map_home_view.dart';
import 'ui/features/map/map_view_model.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.initialize();
  await SupabaseService.initialize();

  final storage = TrackingStorageService();
  GlobalErrorHandler.install(storage: storage);
  final trackingService = BackgroundTrackingService(storage: storage);
  await trackingService.configure();

  runApp(
    PinCocheApp(
      storage: storage,
      trackingService: trackingService,
    ),
  );
}

class PinCocheApp extends StatefulWidget {
  const PinCocheApp({
    super.key,
    required this.storage,
    required this.trackingService,
    this.splashDuration = const Duration(milliseconds: 1100),
  });

  final TrackingStorageService storage;
  final BackgroundTrackingService trackingService;
  final Duration splashDuration;

  @override
  State<PinCocheApp> createState() => _PinCocheAppState();
}

class _PinCocheAppState extends State<PinCocheApp> {
  late final AuthViewModel _authViewModel;
  late final GroupViewModel _groupViewModel;
  late final MapViewModel _mapViewModel;

  Timer? _splashTimer;
  bool _showInitialSplash = true;
  String? _loadedUserId;
  bool _mapInitializedForUser = false;
  String _appVersion = AppConfig.defaultVersion;
  ThemeMode _themeMode = ThemeMode.system;
  UserAvatarPreference _userAvatar = const UserAvatarPreference();

  @override
  void initState() {
    super.initState();
    if (widget.splashDuration > Duration.zero) {
      _splashTimer = Timer(widget.splashDuration, () {
        if (mounted) {
          setState(() => _showInitialSplash = false);
        }
      });
    } else {
      _showInitialSplash = false;
    }
    _authViewModel = AuthViewModel(
      authRepository: AuthRepository(authService: AuthService()),
      storage: widget.storage,
    );
    final useDemoRepos = AppConfig.demoMode || !AppConfig.isSupabaseConfigured;
    _groupViewModel = GroupViewModel(
      groupRepository:
          useDemoRepos ? DemoGroupRepository() : GroupRepository(),
    );
    _mapViewModel = MapViewModel(
      parkingRepository:
          useDemoRepos ? DemoParkingRepository() : ParkingRepository(),
      storage: widget.storage,
      trackingService: widget.trackingService,
      isDemoMode: useDemoRepos,
    );

    _authViewModel.addListener(_onAuthChanged);
    _groupViewModel.addListener(_onGroupsChanged);
    unawaited(_loadAppVersion());
    unawaited(_loadThemeMode());
    unawaited(_loadUserAvatar());
    _onAuthChanged();
  }

  Future<void> _loadThemeMode() async {
    try {
      final raw = await widget.storage.loadThemeMode();
      if (!mounted) return;
      setState(() {
        _themeMode = switch (raw) {
          'light' => ThemeMode.light,
          'dark' => ThemeMode.dark,
          _ => ThemeMode.system,
        };
      });
    } catch (_) {}
  }

  void _updateThemeMode(ThemeMode mode) {
    setState(() => _themeMode = mode);
    unawaited(
      widget.storage.saveThemeMode(switch (mode) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      }),
    );
  }

  Future<void> _loadAppVersion() async {
    var versionLabel = AppConfig.defaultVersion;
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.version.isNotEmpty) {
        if (mounted) {
          setState(() => _appVersion = info.version);
        }
        versionLabel = info.buildNumber.isNotEmpty
            ? '${info.version}+${info.buildNumber}'
            : info.version;
      }
    } catch (_) {}

    try {
      final prev = await widget.storage.loadLastAppVersion();
      final deviceLabel = await DeviceBridgeService().getDeviceLabel();
      if (prev != null && prev.isNotEmpty && prev != versionLabel) {
        await widget.storage.appendDebugLog(
          'App actualizada: v$prev -> v$versionLabel ($deviceLabel).',
        );
      } else {
        await widget.storage.appendDebugLog(
          'App iniciada: pinCoche v$versionLabel ($deviceLabel).',
        );
      }
      await widget.storage.saveLastAppVersion(versionLabel);
    } catch (_) {}
  }

  Future<void> _loadUserAvatar() async {
    try {
      final pref = await widget.storage.loadUserAvatar();
      if (mounted) {
        setState(() => _userAvatar = pref);
      }
    } catch (_) {}
  }

  void _updateUserAvatar(UserAvatarPreference pref) {
    setState(() => _userAvatar = pref);
    unawaited(widget.storage.saveUserAvatar(pref));
  }

  void _onAuthChanged() {
    if (!_authViewModel.isSignedIn) {
      final hadSession = _loadedUserId != null || _mapInitializedForUser;
      _loadedUserId = null;
      _mapInitializedForUser = false;
      if (hadSession) {
        final explicitSignOut = _authViewModel.lastSignOutWasExplicit;
        if (explicitSignOut) {
          _userAvatar = const UserAvatarPreference();
        } else {
          unawaited(
            widget.storage.appendDebugLog(
              'Sesión expirada o no disponible; se conservan confirmación pendiente, logs y ajustes locales.',
            ),
          );
        }
        _groupViewModel.clearSession();
        unawaited(_mapViewModel.clearSession(wipeLocalData: explicitSignOut));
      }
      return;
    }

    final uid = _authViewModel.currentUserId;
    if (uid == _loadedUserId) return;
    _loadedUserId = uid;
    _mapInitializedForUser = false;
    unawaited(_loadUserAvatar());

    if (_authViewModel.isDemoMode || AppConfig.isSupabaseConfigured) {
      unawaited(_groupViewModel.loadAll());
    }
  }

  void _onGroupsChanged() {
    if (!_authViewModel.isSignedIn) return;
    if (_groupViewModel.groups.isEmpty) {
      if (_mapInitializedForUser) {
        unawaited(_mapViewModel.updateVehicles(const []));
      }
      return;
    }
    if (!_mapInitializedForUser) {
      _mapInitializedForUser = true;
      unawaited(_mapViewModel.initialize(_groupViewModel.vehicles));
    } else {
      unawaited(_mapViewModel.updateVehicles(_groupViewModel.vehicles));
    }
  }

  @override
  void dispose() {
    _splashTimer?.cancel();
    _authViewModel.removeListener(_onAuthChanged);
    _groupViewModel.removeListener(_onGroupsChanged);
    _authViewModel.dispose();
    _groupViewModel.dispose();
    _mapViewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: _themeMode,
      home: ListenableBuilder(
        listenable: Listenable.merge([_authViewModel, _groupViewModel]),
        builder: (context, _) {
          final Widget child;
          if (_showInitialSplash ||
              (_authViewModel.isSignedIn &&
                  !_groupViewModel.hasLoadedOnce &&
                  _groupViewModel.isLoading)) {
            child = const SplashScreen(key: ValueKey('splash'));
          } else if (!_authViewModel.isSignedIn) {
            child = LoginView(
              key: const ValueKey('login'),
              viewModel: _authViewModel,
            );
          } else if (_groupViewModel.groups.isEmpty) {
            child = GroupOnboardingView(
              key: const ValueKey('onboarding'),
              viewModel: _groupViewModel,
              onSignOut: _authViewModel.signOut,
            );
          } else {
            child = MapHomeView(
              key: const ValueKey('home'),
              viewModel: _mapViewModel,
              storage: widget.storage,
              trackingService: widget.trackingService,
              userDisplayName: _authViewModel.userDisplayName,
              activeGroupName: _groupViewModel.activeGroup?.name ?? 'Familia',
              userAvatar: _userAvatar,
              userGooglePhotoUrl: _authViewModel.userGooglePhotoUrl,
              appVersion: _appVersion,
              themeMode: _themeMode,
              onThemeModeChanged: _updateThemeMode,
              onUpdateUserAvatar: _updateUserAvatar,
              onOpenGroupManagement: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => GroupManagementView(
                      viewModel: _groupViewModel,
                      currentUserId: _authViewModel.currentUserId,
                      storage: widget.storage,
                      onBluetoothBindingsChanged: () =>
                          unawaited(_mapViewModel.refreshParkings()),
                      onSignOut: () {
                        Navigator.of(context).popUntil((r) => r.isFirst);
                        _authViewModel.signOut();
                      },
                    ),
                  ),
                );
              },
              onScanQr: () async {
                final raw = await Navigator.of(context).push<String>(
                  MaterialPageRoute<String>(
                    builder: (_) => const QrScannerView(),
                  ),
                );
                if (raw != null) {
                  await _groupViewModel.redeemQrPayload(raw);
                }
              },
              onSignOut: _authViewModel.signOut,
              onDeleteAccount: () => unawaited(_authViewModel.deleteAccount()),
            );
          }

          return AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child: child,
          );
        },
      ),
    );
  }
}
