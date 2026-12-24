import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/app_config.dart';
import '../../../core/utils/geo_utils.dart';
import '../../../data/services/log_exporter.dart';
import '../../../data/services/tracking_storage_service.dart';
import '../../../domain/models/parking_location.dart';
import '../../../domain/models/user_avatar.dart';
import '../../../domain/models/vehicle.dart';
import '../../../domain/models/walking_route.dart';
import '../../../features/tracking/background_tracking_service.dart';
import '../../core/widgets/update_available_dialog.dart';
import '../../core/widgets/user_avatar_picker_dialog.dart';
import 'developer_menu_view.dart';
import 'history_bottom_sheet.dart';
import 'location_disclosure_dialog.dart';
import 'map_marker_painter.dart';
import 'map_view_model.dart';
import 'parking_disambiguation_sheet.dart';
import 'permissions_status_view.dart';
import 'vehicle_bottom_card.dart';
import 'walking_steps_sheet.dart';
import 'widgets/active_route_card.dart';
import 'widgets/map_drawer.dart';
import 'widgets/map_top_bar.dart';
import 'widgets/offline_queue_banner.dart';
import 'widgets/user_account_sheet.dart';

/// Pantalla principal centrada en el mapa open-source (MapLibre + OpenStreetMap).
class MapHomeView extends StatefulWidget {
  const MapHomeView({
    super.key,
    required this.viewModel,
    required this.storage,
    required this.trackingService,
    required this.userDisplayName,
    required this.activeGroupName,
    required this.userAvatar,
    this.userGooglePhotoUrl,
    required this.appVersion,
    this.themeMode = ThemeMode.system,
    this.onThemeModeChanged,
    required this.onUpdateUserAvatar,
    required this.onOpenGroupManagement,
    required this.onScanQr,
    required this.onSignOut,
    this.onDeleteAccount,
  });

  final MapViewModel viewModel;
  final TrackingStorageService storage;
  final BackgroundTrackingService trackingService;
  final String userDisplayName;
  final String activeGroupName;
  final UserAvatarPreference userAvatar;
  final String? userGooglePhotoUrl;
  final String appVersion;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode>? onThemeModeChanged;
  final ValueChanged<UserAvatarPreference> onUpdateUserAvatar;
  final VoidCallback onOpenGroupManagement;
  final VoidCallback onScanQr;
  final VoidCallback onSignOut;
  final VoidCallback? onDeleteAccount;

  @override
  State<MapHomeView> createState() => _MapHomeViewState();
}

class _MapHomeViewState extends State<MapHomeView>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  MapLibreMapController? _mapController;
  late final AnimationController _pulseController;
  bool _styleLoaded = false;
  bool _hasCenteredInitially = false;
  bool _isSyncingMap = false;
  bool _syncRequestedAgain = false;
  bool _isPickingLocation = false;
  bool _isAdjustingPending = false;
  Vehicle? _pickingForVehicle;
  LatLng? _pickedMapCenter;
  Offset? _pendingScreenPos;
  bool _isProjectingPending = false;
  Brightness? _lastBrightness;
  int _cameraMoveSeq = 0;
  final Set<String> _registeredMarkerImages = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextBrightness = Theme.of(context).brightness;
    if (_lastBrightness != null && _lastBrightness != nextBrightness) {
      _styleLoaded = false;
      _mapController = null;
      _registeredMarkerImages.clear();
    }
    _lastBrightness = nextBrightness;
  }

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    WidgetsBinding.instance.addObserver(this);
    widget.viewModel.addListener(_onViewModelChanged);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(_maybeShowDisclosure()),
    );
  }

  @override
  void dispose() {
    _pulseController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _mapController?.onSymbolTapped.remove(_onSymbolTapped);
    widget.viewModel.removeListener(_onViewModelChanged);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.storage.appendDebugLog('App: en primer plano (resumed).'));
      unawaited(widget.viewModel.onAppResumed());
    } else if (state == AppLifecycleState.paused) {
      unawaited(widget.storage.appendDebugLog('App: pasa a segundo plano (paused).'));
    }
  }

  Future<void> _maybeShowDisclosure() async {
    if (kIsWeb || widget.viewModel.isDemoMode) return;
    final accepted = await widget.storage.isDisclosureAccepted();
    if (!accepted && !widget.viewModel.hasLocationPermission && mounted) {
      await _requestLocationPermissions();
    }
  }

  Future<void> _requestLocationPermissions() async {
    final granted =
        await LocationDisclosureDialog.showAndRequestPermissions(context);
    await widget.storage.setDisclosureAccepted(true);
    await widget.viewModel.refreshPermissionState();
    if (granted) {
      await widget.trackingService.startIfPermitted();
      await widget.viewModel.enableLiveGpsTesting();
    }
  }

  void _showToast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 174),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
  }

  void _syncPulseAnimation() {
    final hasPending =
        widget.viewModel.pendingConfirmation != null && !_isPickingLocation;
    if (hasPending) {
      if (!_pulseController.isAnimating) {
        _pulseController.repeat();
      }
      unawaited(_updatePendingScreenPosition());
    } else {
      if (_pulseController.isAnimating) {
        _pulseController.stop();
      }
      if (_pendingScreenPos != null && mounted) {
        setState(() => _pendingScreenPos = null);
      }
    }
  }

  Future<void> _updatePendingScreenPosition() async {
    final controller = _mapController;
    final pending = widget.viewModel.pendingConfirmation;
    if (controller == null || pending == null || _isProjectingPending) return;
    _isProjectingPending = true;
    try {
      final pt = await controller.toScreenLocation(
        LatLng(pending.latitude, pending.longitude),
      );
      if (!mounted) return;
      final next = Offset(pt.x.toDouble(), pt.y.toDouble());
      if (_pendingScreenPos == null ||
          (next - _pendingScreenPos!).distance > 0.5) {
        setState(() => _pendingScreenPos = next);
      }
    } catch (_) {
    } finally {
      _isProjectingPending = false;
    }
  }

  void _onViewModelChanged() {
    if (_isPickingLocation &&
        !_isAdjustingPending &&
        _pickingForVehicle != null &&
        !widget.viewModel.vehicles.any((v) => v.id == _pickingForVehicle!.id)) {
      setState(() {
        _isPickingLocation = false;
        _pickingForVehicle = null;
        _pickedMapCenter = null;
      });
    }
    _syncPulseAnimation();
    if (_styleLoaded) {
      unawaited(_syncMapAnnotations());
    }
    if (_mapController != null) {
      final bounds = widget.viewModel.consumePendingCameraBounds();
      if (bounds != null) {
        _hasCenteredInitially = true;
        unawaited(_fitCameraBounds(bounds));
      } else {
        final target = widget.viewModel.consumePendingCameraTarget();
        final zoom = widget.viewModel.consumePendingCameraZoom();
        if (target != null) {
          _hasCenteredInitially = true;
          final pending = widget.viewModel.pendingConfirmation;
          final isPendingTarget =
              pending != null &&
              (pending.latitude - target.lat).abs() < 0.00001 &&
              (pending.longitude - target.lon).abs() < 0.00001;
          if (isPendingTarget) {
            unawaited(_focusPendingOnMap(target.lat, target.lon));
          } else {
            unawaited(
              _moveCameraTo(
                LatLng(target.lat, target.lon),
                zoom: zoom ?? 16.8,
              ),
            );
          }
        }
      }
    }
    final msg = widget.viewModel.consumeStatusMessage();
    if (msg != null) {
      _showToast(msg);
    }
  }

  Future<void> _focusPendingOnMap(double lat, double lon) async {
    const delta = 0.00075;
    await _fitCameraBounds(
      (
        minLat: lat - delta,
        minLon: lon - delta,
        maxLat: lat + delta,
        maxLon: lon + delta,
      ),
      bottomPadding: 340,
    );
    await _updatePendingScreenPosition();
  }

  Future<void> _syncMapAnnotations() async {
    final controller = _mapController;
    if (controller == null || !_styleLoaded) return;
    if (_isSyncingMap) {
      _syncRequestedAgain = true;
      return;
    }

    _isSyncingMap = true;
    try {
      final pos = widget.viewModel.myPosition;
      final isPaused = widget.viewModel.isPaused;

      if (pos != null && !isPaused) {
        try {
          await controller.updateManualLocation(
            ManualLocationUpdate(
              target: LatLng(pos.latitude, pos.longitude),
              horizontalAccuracy: pos.accuracy,
              speed: pos.speed,
              bearing: pos.heading,
              timestamp: pos.timestamp,
            ),
          );
        } catch (_) {}
      }

      await controller.clearLines();
      await controller.clearCircles();
      await controller.clearSymbols();

      final activeRoute = widget.viewModel.activeRoute;
      if (activeRoute != null && activeRoute.points.length >= 2) {
        final geometry = activeRoute.points
            .map((p) => LatLng(p.latitude, p.longitude))
            .toList();
        await controller.addLine(
          LineOptions(
            geometry: geometry,
            lineColor: '#FFFFFF',
            lineWidth: 8.5,
            lineOpacity: 0.9,
            lineGapWidth: 0.0,
            lineOffset: 0.0,
            lineBlur: 0.0,
            lineJoin: 'round',
          ),
        );
        await controller.addLine(
          LineOptions(
            geometry: geometry,
            lineColor: activeRoute.isFallbackStraightLine
                ? '#2563EB'
                : '#0F766E',
            lineWidth: 5.0,
            lineOpacity: activeRoute.isFallbackStraightLine ? 0.75 : 0.95,
            lineGapWidth: 0.0,
            lineOffset: 0.0,
            lineBlur: 0.0,
            lineJoin: 'round',
          ),
        );
        if (pos == null || isPaused) {
          await controller.addCircle(
            _circleOptions(
              geometry: LatLng(
                activeRoute.origin.latitude,
                activeRoute.origin.longitude,
              ),
              radius: 7,
              color: '#2563EB',
              opacity: 0.95,
              strokeWidth: 2,
            ),
          );
        }
      }

      if (pos != null && !isPaused) {
        await controller.addCircle(
          _circleOptions(
            geometry: LatLng(pos.latitude, pos.longitude),
            radius: 18,
            color: '#3B82F6',
            opacity: 0.20,
          ),
        );
        await controller.addCircle(
          _circleOptions(
            geometry: LatLng(pos.latitude, pos.longitude),
            radius: 8,
            color: '#2563EB',
            opacity: 0.95,
            strokeWidth: 2.5,
          ),
        );
      }

      final selectedId = widget.viewModel.selectedVehicle?.id;
      final orderedVehicles = [
        ...widget.viewModel.vehicles.where((v) => v.id != selectedId),
        ...widget.viewModel.vehicles.where((v) => v.id == selectedId),
      ];
      for (final vehicle in orderedVehicles) {
        final history =
            widget.viewModel.parkingsByVehicle[vehicle.id] ?? const [];
        if (history.isEmpty) continue;

        final isSelected = vehicle.id == selectedId;
        for (var i = 0; i < history.length; i++) {
          if (i > 0 && (!isSelected || !widget.viewModel.showHistoryPins)) {
            continue;
          }
          final loc = history[i];
          final isLatest = i == 0;
          if (isLatest) {
            final imageKey =
                'pin_${vehicle.colorHex}_${vehicle.iconKey}_${isSelected ? 'sel' : 'norm'}';
            var imageReady = _registeredMarkerImages.contains(imageKey);
            if (!imageReady) {
              try {
                final bytes = await MapMarkerPainter.renderVehiclePin(
                  color: GeoUtils.parseColorHex(vehicle.colorHex),
                  iconKey: vehicle.iconKey,
                  isSelected: isSelected,
                );
                await controller.addImage(imageKey, bytes);
                _registeredMarkerImages.add(imageKey);
                imageReady = true;
              } catch (_) {
                imageReady = false;
              }
            }

            if (imageReady) {
              await controller.addSymbol(
                _symbolOptions(
                  geometry: LatLng(loc.latitude, loc.longitude),
                  iconImage: imageKey,
                  iconSize: 0.55,
                  textField: vehicle.name,
                  textSize: isSelected ? 12 : 11,
                  textOffset: const Offset(0, 2.0),
                  zIndex: isSelected ? 2 : 1,
                ),
                {'vehicleId': vehicle.id},
              );
            } else {
              await controller.addCircle(
                _circleOptions(
                  geometry: LatLng(loc.latitude, loc.longitude),
                  radius: isSelected ? 12 : 9,
                  color: vehicle.colorHex,
                  opacity: 0.95,
                  strokeWidth: 3,
                ),
              );
              await controller.addSymbol(
                _symbolOptions(
                  geometry: LatLng(loc.latitude, loc.longitude),
                  textField: vehicle.name,
                  textSize: 12,
                  textOffset: const Offset(0, 1.5),
                  zIndex: isSelected ? 2 : 1,
                ),
                {'vehicleId': vehicle.id},
              );
            }
          } else {
            await controller.addCircle(
              _circleOptions(
                geometry: LatLng(loc.latitude, loc.longitude),
                radius: 6,
                color: vehicle.colorHex,
                opacity: 0.45,
                strokeWidth: 1.5,
              ),
            );
            await controller.addSymbol(
              _symbolOptions(
                geometry: LatLng(loc.latitude, loc.longitude),
                textField: '#${i + 1}',
                textSize: 10,
                textOffset: const Offset(0, 1.5),
              ),
            );
          }
        }
      }

      final pendingConf = widget.viewModel.pendingConfirmation;
      if (pendingConf != null && !_isPickingLocation) {
        final pendingLatLng = LatLng(
          pendingConf.latitude,
          pendingConf.longitude,
        );
        await controller.addCircle(
          _circleOptions(
            geometry: pendingLatLng,
            radius: 16,
            color: '#F59E0B',
            opacity: 0.25,
          ),
        );
        await controller.addCircle(
          _circleOptions(
            geometry: pendingLatLng,
            radius: 9,
            color: '#D97706',
            opacity: 0.95,
            strokeWidth: 2.5,
          ),
        );
        await controller.addSymbol(
          _symbolOptions(
            geometry: pendingLatLng,
            textField: 'Nuevo aparcamiento',
            textSize: 12,
            textOffset: const Offset(0, 1.9),
            zIndex: 4,
          ),
        );
        unawaited(_updatePendingScreenPosition());
      }

      if (!_hasCenteredInitially &&
          (pendingConf != null ||
              widget.viewModel.initialUserLocation != null ||
              widget.viewModel.selectedLatestParking != null)) {
        _hasCenteredInitially = true;
        if (pendingConf != null) {
          await _focusPendingOnMap(pendingConf.latitude, pendingConf.longitude);
        } else {
          await _centerOnSelectedOrSelf();
        }
      }
    } finally {
      _isSyncingMap = false;
      if (_syncRequestedAgain) {
        _syncRequestedAgain = false;
        unawaited(_syncMapAnnotations());
      }
    }
  }

  Future<void> _moveCameraTo(LatLng target, {double zoom = 16.8}) async {
    final controller = _mapController;
    if (controller == null) return;
    final seq = ++_cameraMoveSeq;
    final update = CameraUpdate.newLatLngZoom(target, zoom);
    try {
      final completed = await controller.easeCamera(
        update,
        duration: const Duration(milliseconds: 550),
      );
      if (seq != _cameraMoveSeq) return;
      if (completed != true) {
        await controller.moveCamera(update);
      }
    } catch (_) {
      if (seq != _cameraMoveSeq) return;
      try {
        await controller.moveCamera(update);
      } catch (_) {}
    }
  }

  Future<void> _fitCameraBounds(
    ({double minLat, double minLon, double maxLat, double maxLon}) bounds, {
    double bottomPadding = 260,
  }) async {
    final controller = _mapController;
    if (controller == null) return;
    final seq = ++_cameraMoveSeq;
    var minLat = bounds.minLat.clamp(-85.0, 85.0);
    var maxLat = bounds.maxLat.clamp(-85.0, 85.0);
    var minLon = bounds.minLon.clamp(-180.0, 180.0);
    var maxLon = bounds.maxLon.clamp(-180.0, 180.0);
    if ((maxLat - minLat) < 0.0002) {
      minLat -= 0.0005;
      maxLat += 0.0005;
    }
    if ((maxLon - minLon) < 0.0002) {
      minLon -= 0.0005;
      maxLon += 0.0005;
    }
    final update = CameraUpdate.newLatLngBounds(
      LatLngBounds(
        southwest: LatLng(minLat, minLon),
        northeast: LatLng(maxLat, maxLon),
      ),
      left: 48,
      top: 120,
      right: 48,
      bottom: bottomPadding,
    );
    try {
      final completed = await controller.easeCamera(
        update,
        duration: const Duration(milliseconds: 600),
      );
      if (seq != _cameraMoveSeq) return;
      if (completed != true) {
        await controller.moveCamera(update);
      }
    } catch (_) {
      if (seq != _cameraMoveSeq) return;
      try {
        await controller.moveCamera(update);
      } catch (_) {}
    }
  }

  CircleOptions _circleOptions({
    required LatLng geometry,
    required double radius,
    required String color,
    double opacity = 0.95,
    double strokeWidth = 0.0,
    String strokeColor = '#FFFFFF',
  }) {
    return CircleOptions(
      geometry: geometry,
      circleRadius: radius,
      circleColor: color,
      circleOpacity: opacity,
      circleBlur: 0.0,
      circleStrokeWidth: strokeWidth,
      circleStrokeColor: strokeColor,
      circleStrokeOpacity: strokeWidth > 0 ? 1.0 : 0.0,
    );
  }

  SymbolOptions _symbolOptions({
    required LatLng geometry,
    required String textField,
    required double textSize,
    required Offset textOffset,
    String? iconImage,
    double iconSize = 1.0,
    int zIndex = 0,
  }) {
    return SymbolOptions(
      geometry: geometry,
      iconImage: iconImage,
      iconSize: iconSize,
      iconRotate: 0.0,
      iconOffset: Offset.zero,
      iconAnchor: 'center',
      iconOpacity: 1.0,
      iconColor: '#000000',
      iconHaloColor: '#000000',
      iconHaloWidth: 0.0,
      iconHaloBlur: 0.0,
      textField: textField,
      textSize: textSize,
      textMaxWidth: 10.0,
      textLetterSpacing: 0.0,
      textJustify: 'center',
      textAnchor: 'center',
      textRotate: 0.0,
      textTransform: 'none',
      textOffset: textOffset,
      textOpacity: 1.0,
      textColor: '#0F172A',
      textHaloColor: '#FFFFFF',
      textHaloWidth: 1.5,
      textHaloBlur: 0.0,
      zIndex: zIndex,
    );
  }

  void _openWalkingStepsSheet(WalkingRoute route) {
    FocusManager.instance.primaryFocus?.unfocus();
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => WalkingStepsSheet(
          route: route,
          onFocusPoint: (pt) => unawaited(
            _moveCameraTo(LatLng(pt.latitude, pt.longitude), zoom: 17.5),
          ),
        ),
      ),
    );
  }

  void _onSymbolTapped(Symbol symbol) {
    final vehicleId = symbol.data?['vehicleId'] as String?;
    if (vehicleId == null) return;
    for (final v in widget.viewModel.vehicles) {
      if (v.id == vehicleId) {
        unawaited(widget.viewModel.selectVehicle(v));
        return;
      }
    }
  }

  Future<void> _centerOnSelectedOrSelf() async {
    final userLoc = widget.viewModel.initialUserLocation;
    if (userLoc != null) {
      await _moveCameraTo(
        LatLng(userLoc.latitude, userLoc.longitude),
        zoom: 16.0,
      );
      return;
    }
    final latest = widget.viewModel.selectedLatestParking;
    if (latest != null) {
      await _moveCameraTo(
        LatLng(latest.latitude, latest.longitude),
        zoom: 16.0,
      );
    }
  }

  Future<void> _centerOnMyLocation() async {
    if (!widget.viewModel.isListeningRealGps) {
      await widget.viewModel.enableLiveGpsTesting();
    } else {
      await widget.viewModel.refreshPermissionState();
    }
    if (_styleLoaded) {
      unawaited(_syncMapAnnotations());
    }
    final pos = widget.viewModel.myPosition;
    if (pos != null) {
      await _moveCameraTo(LatLng(pos.latitude, pos.longitude), zoom: 17.0);
    }
  }

  Future<void> _focusLocation(ParkingLocation loc) async {
    await _moveCameraTo(LatLng(loc.latitude, loc.longitude), zoom: 17.0);
  }

  void _openHistorySheet(Vehicle vehicle) {
    FocusManager.instance.primaryFocus?.unfocus();
    unawaited(
      widget.viewModel.syncAndLoadRemoteLogs(appVersion: widget.appVersion),
    );
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => ListenableBuilder(
          listenable: widget.viewModel,
          builder: (_, _) => HistoryBottomSheet(
            vehicle: widget.viewModel.selectedVehicle ?? vehicle,
            history: widget.viewModel.selectedHistory,
            debugLogs: widget.viewModel.debugLogs,
            remoteDeviceLogs: widget.viewModel.remoteDeviceLogs,
            isSyncingLogs: widget.viewModel.isSyncingRemoteLogs,
            onSyncLogs: widget.viewModel.isDemoMode
                ? null
                : () => unawaited(
                    widget.viewModel.syncAndLoadRemoteLogs(
                      appVersion: widget.appVersion,
                    ),
                  ),
            onExportLogs: (text, slug) {
              final now = DateTime.now();
              String two(int n) => n.toString().padLeft(2, '0');
              final stamp =
                  '${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}';
              return exportDebugLogTxt(
                text: text,
                filename: 'pincoche-logs-$slug-$stamp.txt',
              );
            },
            onFocusLocation: _focusLocation,
            onClearLogs: () => unawaited(widget.viewModel.clearLogs()),
          ),
        ),
      ),
    );
  }

  Future<void> _openManualParkOptions(
    Vehicle vehicle, {
    required bool confirmOverwriteIfGps,
  }) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Text(
                  'Fijar ubicación de ${vehicle.name}',
                  style: Theme.of(sheetContext).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.my_location_rounded),
                title: const Text('Usar mi ubicación GPS actual'),
                subtitle: const Text('Guarda el punto donde te encuentras ahora'),
                onTap: () => Navigator.of(sheetContext).pop('gps'),
              ),
              ListTile(
                leading: const Icon(Icons.touch_app_rounded),
                title: const Text('Elegir punto en el mapa'),
                subtitle: const Text(
                  'Mueve el marcador hasta el lugar donde aparcó',
                ),
                onTap: () => Navigator.of(sheetContext).pop('map'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'map') {
      _startMapLocationPicker(vehicle);
      return;
    }

    if (confirmOverwriteIfGps) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Guardar ubicación manualmente'),
          content: Text(
            '¿Quieres sustituir el último aparcamiento de ${vehicle.name} '
            'por tu ubicación GPS actual?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Guardar aquí'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    await widget.viewModel.parkSelectedVehicleHere();
  }

  void _startMapLocationPicker(Vehicle vehicle) {
    final camTarget = _mapController?.cameraPosition?.target;
    final latest = widget.viewModel.selectedLatestParking;
    final userLoc = widget.viewModel.initialUserLocation;
    final initialCenter =
        camTarget ??
        (latest != null
            ? LatLng(latest.latitude, latest.longitude)
            : (userLoc != null
                  ? LatLng(userLoc.latitude, userLoc.longitude)
                  : const LatLng(40.4168, -3.7038)));
    setState(() {
      _isPickingLocation = true;
      _isAdjustingPending = false;
      _pickingForVehicle = vehicle;
      _pickedMapCenter = initialCenter;
    });
    _syncPulseAnimation();
  }

  void _startAdjustPendingLocationPicker() {
    final pending = widget.viewModel.pendingConfirmation;
    if (pending == null) return;
    final target = LatLng(pending.latitude, pending.longitude);
    setState(() {
      _isPickingLocation = true;
      _isAdjustingPending = true;
      _pickingForVehicle = widget.viewModel.selectedVehicle;
      _pickedMapCenter = target;
    });
    _syncPulseAnimation();
    unawaited(_moveCameraTo(target, zoom: 18.0));
  }

  Future<void> _confirmPickedMapLocation() async {
    final target = _mapController?.cameraPosition?.target ?? _pickedMapCenter;
    final wasAdjustingPending = _isAdjustingPending;
    final vehicle = _pickingForVehicle ?? widget.viewModel.selectedVehicle;
    setState(() {
      _isPickingLocation = false;
      _isAdjustingPending = false;
      _pickingForVehicle = null;
      _pickedMapCenter = null;
    });
    _syncPulseAnimation();
    if (target == null) return;
    if (wasAdjustingPending) {
      await widget.viewModel.updatePendingConfirmationLocation(
        latitude: target.latitude,
        longitude: target.longitude,
      );
      return;
    }
    if (vehicle == null) return;
    await widget.viewModel.selectVehicle(vehicle, focusOnMap: false);
    await widget.viewModel.parkSelectedVehicleAt(
      latitude: target.latitude,
      longitude: target.longitude,
    );
  }

  Future<void> _handleMapLongPress(LatLng coords) async {
    if (_isPickingLocation || !mounted) return;
    final vehicle = widget.viewModel.selectedVehicle;
    if (vehicle == null) return;

    final addressFuture = widget.viewModel.lookupAddressLabel(
      coords.latitude,
      coords.longitude,
    );

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('¿Situar ${vehicle.name} aquí?'),
        content: FutureBuilder<String?>(
          future: addressFuture,
          builder: (context, snapshot) {
            final coordText =
                '${coords.latitude.toStringAsFixed(5)}, ${coords.longitude.toStringAsFixed(5)}';
            if (snapshot.connectionState == ConnectionState.waiting) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Se guardará este punto del mapa ($coordText).'),
                  const SizedBox(height: 8),
                  const LinearProgressIndicator(minHeight: 2),
                ],
              );
            }
            final addr = snapshot.data;
            return Text(
              addr != null && addr.isNotEmpty
                  ? 'Se guardará el aparcamiento cerca de $addr.'
                  : 'Se guardará este punto del mapa ($coordText).',
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Guardar aquí'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      final resolvedAddress = await addressFuture;
      await widget.viewModel.parkSelectedVehicleAt(
        latitude: coords.latitude,
        longitude: coords.longitude,
        addressLabel: resolvedAddress,
      );
    }
  }

  void _openUserSheet() {
    FocusManager.instance.primaryFocus?.unfocus();
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        builder: (_) => UserAccountSheet(
          userDisplayName: widget.userDisplayName,
          activeGroupName: widget.activeGroupName,
          isDemoMode: widget.viewModel.isDemoMode,
          userAvatar: widget.userAvatar,
          userGooglePhotoUrl: widget.userGooglePhotoUrl,
          onCustomizeAvatar: () => unawaited(_openAvatarPicker()),
          onOpenGroupManagement: widget.onOpenGroupManagement,
          onScanQr: widget.onScanQr,
          onSignOut: widget.onSignOut,
          onDeleteAccount: widget.onDeleteAccount == null
              ? null
              : () => unawaited(_confirmDeleteAccount()),
        ),
      ),
    );
  }

  Future<void> _confirmDeleteAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => const _DeleteAccountDialog(),
    );
    if (confirmed == true && mounted) {
      widget.onDeleteAccount?.call();
    }
  }

  Future<void> _openAvatarPicker() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final updated = await showDialog<UserAvatarPreference>(
      context: context,
      builder: (_) => UserAvatarPickerDialog(
        initialPreference: widget.userAvatar,
        displayName: widget.userDisplayName,
        googlePhotoUrl: widget.userGooglePhotoUrl,
      ),
    );
    if (updated != null && mounted) {
      widget.onUpdateUserAvatar(updated);
    }
  }

  String _formatParkedTime(DateTime parkedAt) {
    final diff = DateTime.now().difference(parkedAt.toLocal());
    if (diff.inMinutes < 1) return 'Hace un momento';
    if (diff.inMinutes < 60) return 'Hace ${diff.inMinutes} min';
    if (diff.inHours < 24) return 'Hace ${diff.inHours} h';
    return DateFormat('dd/MM HH:mm').format(parkedAt.toLocal());
  }

  void _openPermissionsStatusView() {
    FocusManager.instance.primaryFocus?.unfocus();
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PermissionsStatusView(
            viewModel: widget.viewModel,
            onRequestLocationPermissions: _requestLocationPermissions,
          ),
        ),
      ),
    );
  }

  void _openDeveloperMenu() {
    FocusManager.instance.primaryFocus?.unfocus();
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => DeveloperMenuView(
            viewModel: widget.viewModel,
            onShowManualParkDialog: () {
              final selected = widget.viewModel.selectedVehicle;
              if (selected == null) {
                _showToast('Añade un vehículo primero para probar este diálogo.');
                return;
              }
              unawaited(
                _openManualParkOptions(
                  selected,
                  confirmOverwriteIfGps:
                      widget.viewModel.selectedLatestParking != null,
                ),
              );
            },
            onShowLongPressDialog: () {
              final latest = widget.viewModel.selectedLatestParking;
              final userLoc = widget.viewModel.initialUserLocation;
              final coords = latest != null
                  ? LatLng(latest.latitude, latest.longitude)
                  : (userLoc != null
                        ? LatLng(userLoc.latitude, userLoc.longitude)
                        : const LatLng(40.42250, -3.68600));
              unawaited(_handleMapLongPress(coords));
            },
            onShowDisclosureDialog: () {
              unawaited(
                showDialog<void>(
                  context: context,
                  builder: (_) => const LocationDisclosureDialog(),
                ),
              );
            },
            onShowUpdateDialog: () {
              unawaited(
                widget.storage.appendDebugLog(
                  '[TEST MODALES] Mostrado aviso de «Nueva versión disponible».',
                ),
              );
              unawaited(
                UpdateAvailableDialog.show(
                  context,
                  currentVersion: widget.appVersion,
                  latestVersion: '0.6.0',
                  notes:
                      '• Mejoras de estabilidad en segundo plano.\n• Modo oscuro automático.\n• Ejemplo de aviso de actualización.',
                  isTest: true,
                ),
              );
            },
            onSimulateSessionDrop: () async {
              if (widget.viewModel.pendingConfirmation == null) {
                await widget.viewModel.triggerTestSingleVehiclePrompt();
              }
              final before = await widget.storage.loadPendingConfirmation();
              final logsBefore = await widget.storage.loadDebugLogs();
              await widget.storage.appendDebugLog(
                '[TEST MODALES] Simulación pérdida de sesión: pendiente=${before != null}, logs=${logsBefore.length}.',
              );
              if (!mounted) return;
              _showToast(
                before != null
                    ? 'OK: confirmación pendiente y ${logsBefore.length} líneas de log siguen intactas en almacenamiento local.'
                    : 'No había confirmación pendiente que comprobar.',
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final allowDevMenu = kDebugMode || widget.viewModel.isDemoMode;

    return ListenableBuilder(
      listenable: widget.viewModel,
      builder: (context, _) {
        final selected = widget.viewModel.selectedVehicle;
        final latest = widget.viewModel.selectedLatestParking;
        final distance = widget.viewModel.distanceToSelectedVehicleMeters;
        final pendingConf = widget.viewModel.pendingConfirmation;
        final userLoc = widget.viewModel.initialUserLocation;
        final initialTarget = pendingConf != null
            ? LatLng(pendingConf.latitude, pendingConf.longitude)
            : (userLoc != null
                  ? LatLng(userLoc.latitude, userLoc.longitude)
                  : (latest != null
                        ? LatLng(latest.latitude, latest.longitude)
                        : const LatLng(40.4168, -3.7038)));
        final initialZoom = pendingConf != null
            ? 17.5
            : (userLoc != null ? 16.0 : (latest != null ? 15.5 : 6.0));

        return Scaffold(
          key: _scaffoldKey,
          drawer: MapDrawer(
            activeGroupName: widget.activeGroupName,
            selectedVehicle: selected,
            showHistoryPins: widget.viewModel.showHistoryPins,
            isPaused: widget.viewModel.isPaused,
            isListeningRealGps: widget.viewModel.isListeningRealGps,
            showDeveloperMenuOption: allowDevMenu,
            themeMode: widget.themeMode,
            onThemeModeChanged: widget.onThemeModeChanged,
            appVersion: widget.appVersion,
            hasBackgroundPermission: widget.viewModel.hasBackgroundPermission,
            isIgnoringBatteryOptimizations:
                widget.viewModel.isIgnoringBatteryOptimizations,
            missingPermissionsCount:
                widget.viewModel.permissionsStatus.missingCriticalCount,
            isDemoMode: widget.viewModel.isDemoMode,
            onToggleHistoryPins: () {
              widget.viewModel.toggleShowHistoryPins();
              unawaited(_syncMapAnnotations());
            },
            onOpenHistory: () {
              if (selected != null) _openHistorySheet(selected);
            },
            onRefreshParkings: () => unawaited(widget.viewModel.refreshParkings()),
            onTogglePrivacyPause: () =>
                unawaited(widget.viewModel.togglePrivacyPause()),
            onRequestOrEnableGps: () {
              if (!kIsWeb && !widget.viewModel.isDemoMode) {
                unawaited(_requestLocationPermissions());
              } else {
                unawaited(widget.viewModel.enableLiveGpsTesting());
              }
            },
            onRequestBatteryOptimization: () => unawaited(
              widget.viewModel.requestDisableBatteryOptimization(),
            ),
            onOpenPermissionsStatus: _openPermissionsStatusView,
            onOpenAppBackgroundSettings: () => unawaited(
              widget.viewModel.openAppBackgroundSettings(),
            ),
            onOpenDeveloperMenu: _openDeveloperMenu,
            onOpenGroupManagement: widget.onOpenGroupManagement,
            onScanQr: widget.onScanQr,
          ),
          body: Stack(
            children: [
              Builder(
                builder: (context) {
                  final isDark =
                      Theme.of(context).brightness == Brightness.dark;
                  final mapStyleUrl = isDark
                      ? AppConfig.darkMapStyleUrl
                      : AppConfig.mapStyleUrl;
                  return MapLibreMap(
                    key: ValueKey('map_style_${isDark ? 'dark' : 'light'}'),
                    initialCameraPosition: CameraPosition(
                      target: initialTarget,
                      zoom: initialZoom,
                    ),
                    styleString: mapStyleUrl,
                trackCameraPosition: true,
                onCameraMove: (_) {
                  if (widget.viewModel.pendingConfirmation != null &&
                      !_isPickingLocation) {
                    unawaited(_updatePendingScreenPosition());
                  }
                },
                onCameraIdle: () {
                  if (_isPickingLocation &&
                      _mapController?.cameraPosition != null) {
                    setState(() {
                      _pickedMapCenter = _mapController!.cameraPosition!.target;
                    });
                  }
                  if (widget.viewModel.pendingConfirmation != null &&
                      !_isPickingLocation) {
                    unawaited(_updatePendingScreenPosition());
                  }
                },
                onMapLongClick: (_, coords) =>
                    unawaited(_handleMapLongPress(coords)),
                annotationOrder: const [
                  AnnotationType.fill,
                  AnnotationType.line,
                  AnnotationType.circle,
                  AnnotationType.symbol,
                ],
                locationSource: const ManualLocationSource(),
                myLocationEnabled: !widget.viewModel.isPaused,
                myLocationTrackingMode: MyLocationTrackingMode.none,
                compassEnabled: true,
                compassViewPosition: CompassViewPosition.topRight,
                compassViewMargins:
                    kIsWeb ? null : const Point<double>(12, 76),
                attributionEnabled: true,
                attributionButtonPosition:
                    AttributionButtonPosition.bottomRight,
                attributionButtonMargins:
                    kIsWeb ? null : const Point<double>(12, 6),
                onMapCreated: (controller) {
                  _mapController = controller;
                  controller.onSymbolTapped.add(_onSymbolTapped);
                  final bounds = widget.viewModel.consumePendingCameraBounds();
                  if (bounds != null) {
                    _hasCenteredInitially = true;
                    unawaited(_fitCameraBounds(bounds));
                  } else {
                    final target =
                        widget.viewModel.consumePendingCameraTarget();
                    final zoom = widget.viewModel.consumePendingCameraZoom();
                    if (target != null) {
                      _hasCenteredInitially = true;
                      final pending = widget.viewModel.pendingConfirmation;
                      final isPendingTarget =
                          pending != null &&
                          (pending.latitude - target.lat).abs() < 0.00001 &&
                          (pending.longitude - target.lon).abs() < 0.00001;
                      if (isPendingTarget) {
                        unawaited(_focusPendingOnMap(target.lat, target.lon));
                      } else {
                        unawaited(
                          _moveCameraTo(
                            LatLng(target.lat, target.lon),
                            zoom: zoom ?? 16.8,
                          ),
                        );
                      }
                    }
                  }
                },
                onStyleLoadedCallback: () async {
                  _styleLoaded = true;
                  _registeredMarkerImages.clear();
                  try {
                    await _mapController?.setSymbolIconAllowOverlap(true);
                    await _mapController?.setSymbolTextAllowOverlap(true);
                    if (kIsWeb && _mapController?.symbolManager != null) {
                      for (final layerId
                          in _mapController!.symbolManager!.layerIds) {
                        await _mapController!.setLayerProperties(
                          layerId,
                          SymbolLayerProperties(
                            iconSize: [Expressions.get, 'iconSize'],
                            iconImage: [Expressions.get, 'iconImage'],
                            iconRotate: [Expressions.get, 'iconRotate'],
                            iconOffset: [Expressions.get, 'iconOffset'],
                            iconAnchor: [Expressions.get, 'iconAnchor'],
                            iconOpacity: [Expressions.get, 'iconOpacity'],
                            iconColor: [Expressions.get, 'iconColor'],
                            iconHaloColor: [Expressions.get, 'iconHaloColor'],
                            iconHaloWidth: [Expressions.get, 'iconHaloWidth'],
                            iconHaloBlur: [Expressions.get, 'iconHaloBlur'],
                            textFont: const ['Noto Sans Regular'],
                            textField: [Expressions.get, 'textField'],
                            textSize: [Expressions.get, 'textSize'],
                            textMaxWidth: [Expressions.get, 'textMaxWidth'],
                            textLetterSpacing: [
                              Expressions.get,
                              'textLetterSpacing',
                            ],
                            textJustify: [Expressions.get, 'textJustify'],
                            textAnchor: [Expressions.get, 'textAnchor'],
                            textRotate: [Expressions.get, 'textRotate'],
                            textTransform: [Expressions.get, 'textTransform'],
                            textOffset: [Expressions.get, 'textOffset'],
                            textOpacity: [Expressions.get, 'textOpacity'],
                            textColor: [Expressions.get, 'textColor'],
                            textHaloColor: [Expressions.get, 'textHaloColor'],
                            textHaloWidth: [Expressions.get, 'textHaloWidth'],
                            textHaloBlur: [Expressions.get, 'textHaloBlur'],
                            symbolSortKey: [Expressions.get, 'zIndex'],
                            iconAllowOverlap: true,
                            iconIgnorePlacement: false,
                            textAllowOverlap: true,
                            textIgnorePlacement: false,
                          ),
                        );
                      }
                    }
                  } catch (_) {}
                  unawaited(_syncMapAnnotations());
                },
                  );
                },
              ),
              if (pendingConf != null &&
                  !_isPickingLocation &&
                  _pendingScreenPos != null)
                Positioned(
                  left: _pendingScreenPos!.dx - 44,
                  top: _pendingScreenPos!.dy - 44,
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: _pulseController,
                      builder: (context, _) {
                        final t = _pulseController.value;
                        final ringSize = 26.0 + (t * 62.0);
                        final ringOpacity = (1.0 - t) * 0.65;
                        return SizedBox(
                          width: 88,
                          height: 88,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Container(
                                width: ringSize,
                                height: ringSize,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: const Color(0xFFF59E0B).withValues(
                                    alpha: ringOpacity * 0.45,
                                  ),
                                  border: Border.all(
                                    color: const Color(0xFFD97706).withValues(
                                      alpha: ringOpacity,
                                    ),
                                    width: 2.5,
                                  ),
                                ),
                              ),
                              Container(
                                width: 22,
                                height: 22,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: const Color(0xFFF59E0B),
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 3,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.25,
                                      ),
                                      blurRadius: 6,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              if (_isPickingLocation)
                IgnorePointer(
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Transform.translate(
                          offset: const Offset(0, -18),
                          child: Icon(
                            Icons.location_on_rounded,
                            size: 46,
                            color: colors.primary,
                          ),
                        ),
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: colors.primary,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              SafeArea(
                child: Column(
                  children: [
                    MapTopBar(
                      vehicles: widget.viewModel.vehicles,
                      selectedVehicle: selected,
                      isListeningRealGps: widget.viewModel.isListeningRealGps,
                      userAvatar: widget.userAvatar,
                      userDisplayName: widget.userDisplayName,
                      userGooglePhotoUrl: widget.userGooglePhotoUrl,
                      onOpenDrawer: () {
                        FocusManager.instance.primaryFocus?.unfocus();
                        _scaffoldKey.currentState?.openDrawer();
                      },
                      onSelectVehicle: (v) =>
                          unawaited(widget.viewModel.selectVehicle(v)),
                      onCenterMyLocation: () => unawaited(_centerOnMyLocation()),
                      onOpenUserSheet: _openUserSheet,
                    ),
                    if (widget.viewModel.isPaused)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Chip(
                          avatar: Icon(
                            Icons.visibility_off_rounded,
                            size: 16,
                            color: colors.error,
                          ),
                          label: const Text('De viaje · GPS pausado'),
                          backgroundColor: colors.errorContainer,
                        ),
                      ),
                    if (widget.viewModel.shouldShowOfflineBanner)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                        child: OfflineQueueBanner(
                          pendingCount:
                              widget.viewModel.pendingUploadsCount > 0
                                  ? widget.viewModel.pendingUploadsCount
                                  : 1,
                          isTest: widget.viewModel.isTestOfflineBanner,
                          onRetry: () =>
                              unawaited(widget.viewModel.retryPendingUploads()),
                          onDismiss: widget.viewModel.isTestOfflineBanner
                              ? widget.viewModel.dismissOfflineBanner
                              : null,
                        ),
                      ),
                    const Spacer(),
                    if (pendingConf != null && !_isPickingLocation)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 38),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: MediaQuery.sizeOf(context).height * 0.65,
                          ),
                          child: SingleChildScrollView(
                            child: ParkingDisambiguationBanner(
                              confirmation: pendingConf,
                              onSelectVehicle:
                                  widget.viewModel.resolvePendingConfirmation,
                              onDismiss:
                                  widget.viewModel.dismissPendingConfirmation,
                              onFocusLocation:
                                  widget.viewModel.focusPendingConfirmation,
                              onAdjustLocation:
                                  _startAdjustPendingLocationPicker,
                            ),
                          ),
                        ),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 38),
                        child: _isPickingLocation
                            ? _MapPickerConfirmCard(
                                vehicleName:
                                    (_pickingForVehicle ?? selected)?.name ??
                                    'tu coche',
                                center: _pickedMapCenter,
                                isBusy: widget.viewModel.isBusy,
                                onCancel: () {
                                  setState(() {
                                    _isPickingLocation = false;
                                    _isAdjustingPending = false;
                                    _pickingForVehicle = null;
                                    _pickedMapCenter = null;
                                  });
                                  _syncPulseAnimation();
                                },
                                onConfirm: () =>
                                    unawaited(_confirmPickedMapLocation()),
                              )
                            : (widget.viewModel.activeRoute != null
                                  ? ActiveRouteCard(
                                      route: widget.viewModel.activeRoute!,
                                      onClose:
                                          widget.viewModel.clearActiveRoute,
                                      onShowSteps: () => _openWalkingStepsSheet(
                                        widget.viewModel.activeRoute!,
                                      ),
                                      onFocusRoute:
                                          widget.viewModel.focusActiveRoute,
                                    )
                                  : VehicleBottomCard(
                                      selected: selected,
                                      latest: latest,
                                      parkedTimeLabel: latest == null
                                          ? null
                                          : _formatParkedTime(latest.parkedAt),
                                      distanceMeters: distance,
                                      isBusy: widget.viewModel.isBusy,
                                      isCalculatingRoute:
                                          widget.viewModel.isCalculatingRoute,
                                      onFocusVehicle: selected == null
                                          ? null
                                          : () => unawaited(
                                                widget.viewModel
                                                    .selectVehicle(selected),
                                              ),
                                      onOpenHistory: selected == null
                                          ? null
                                          : () => _openHistorySheet(selected),
                                      onManualPark: selected == null
                                          ? null
                                          : () => unawaited(
                                                _openManualParkOptions(
                                                  selected,
                                                  confirmOverwriteIfGps:
                                                      latest != null,
                                                ),
                                              ),
                                      onStartRoute: widget.viewModel
                                          .startWalkingRouteToSelectedVehicle,
                                      onAddVehicle:
                                          widget.onOpenGroupManagement,
                                    )),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog();

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canConfirm = _controller.text.trim().toUpperCase() == 'ELIMINAR';
    final colors = Theme.of(context).colorScheme;
    return AlertDialog(
      icon: Icon(Icons.delete_forever_rounded, color: colors.error, size: 32),
      title: const Text('Eliminar cuenta y datos'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Esta acción es permanente: borrará tu perfil, tus logs de diagnóstico y tu acceso. Si eres el único miembro de tu grupo, también se eliminarán sus vehículos. Si hay otros familiares, la administración se transferirá automáticamente.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _controller,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Escribe ELIMINAR para confirmar',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed:
              canConfirm ? () => Navigator.of(context).pop(true) : null,
          style: FilledButton.styleFrom(backgroundColor: colors.error),
          child: const Text('Eliminar cuenta'),
        ),
      ],
    );
  }
}

class _MapPickerConfirmCard extends StatelessWidget {
  const _MapPickerConfirmCard({
    required this.vehicleName,
    required this.center,
    required this.isBusy,
    required this.onCancel,
    required this.onConfirm,
  });

  final String vehicleName;
  final LatLng? center;
  final bool isBusy;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final coordLabel = center == null
        ? 'Ajusta la posición bajo el marcador'
        : '${center!.latitude.toStringAsFixed(5)}, ${center!.longitude.toStringAsFixed(5)}';

    return Card(
      elevation: 6,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Mueve el mapa para situar a $vehicleName',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              coordLabel,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: isBusy ? null : onCancel,
                    child: const Text('Cancelar'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    onPressed: isBusy ? null : onConfirm,
                    icon: const Icon(Icons.check_rounded),
                    label: const Text('Confirmar ubicación aquí'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
