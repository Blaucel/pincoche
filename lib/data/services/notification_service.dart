import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../core/config/app_config.dart';
import '../../domain/models/parking_detection.dart';
import '../../domain/models/parking_location.dart';
import '../../features/tracking/background_tracking_service.dart'
    show isPendingSatisfiedByParkings;
import '../repositories/parking_repository.dart';
import 'supabase_service.dart';
import 'tracking_storage_service.dart';

const String kTrackingChannelId = 'pincoche_tracking';
const int kTrackingNotificationId = 888;
const String kParkingPromptChannelId = 'pincoche_parking_prompt';
const int kParkingPromptNotificationId = 901;
const String kVehicleActionPrefix = 'pick_vehicle:';
const String kNoVehicleActionId = 'no_vehicle';

@pragma('vm:entry-point')
Future<void> notificationTapBackground(NotificationResponse response) async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.handleActionResponse(response);
}

/// Genera título y cuerpo claros para la notificación de confirmación de aparcamiento.
({String title, String body}) buildParkingPromptCopy(
  PendingParkingConfirmation pending,
) {
  final names = pending.candidateVehicles.map((v) => v.name).toList();
  final address = pending.addressLabel?.trim();
  final note = pending.locationNote?.trim();
  final timeLabel = pending.formattedTimeLabel;
  final locationPart =
      address != null && address.isNotEmpty ? ' cerca de $address' : '';
  final notePart = note != null && note.isNotEmpty ? ' ($note)' : '';

  if (pending.isSingleVehicle) {
    final name = names.isNotEmpty ? names.first : 'tu vehículo';
    return (
      title: pending.promptTitle,
      body:
          'A las $timeLabel$locationPart$notePart: confirmar aparcamiento de $name. Si ibas en bus o con otra persona, descártalo.',
    );
  }
  if (pending.candidateVehicles.length == 2) {
    return (
      title: pending.promptTitle,
      body:
          'A las $timeLabel$locationPart$notePart: había 2 vehículos (${names.join(', ')}). Elige cuál has conducido.',
    );
  }
  return (
    title: pending.promptTitle,
    body:
        'A las $timeLabel$locationPart$notePart: conflicto entre ${names.join(', ')}. Toca el aviso para elegir o descartar.',
  );
}

/// Construye hasta 3 botones de acción compatibles con Android, garantizando siempre la opción de descartar.
List<AndroidNotificationAction> buildParkingPromptActions(
  PendingParkingConfirmation pending,
) {
  if (pending.isSingleVehicle) {
    final v = pending.candidateVehicles.first;
    return [
      AndroidNotificationAction(
        '$kVehicleActionPrefix${v.id}',
        'Sí, ${v.name}',
        showsUserInterface: false,
        cancelNotification: true,
      ),
      const AndroidNotificationAction(
        kNoVehicleActionId,
        'No he cogido ningún vehículo',
        showsUserInterface: false,
        cancelNotification: true,
      ),
    ];
  }

  // Android muestra hasta 3 acciones directas en la notificación:
  // reservamos la 3.ª para descartar si no se condujo ninguno, y al abrir la app
  // se muestran todos los vehículos candidatos.
  return [
    for (final v in pending.candidateVehicles.take(2))
      AndroidNotificationAction(
        '$kVehicleActionPrefix${v.id}',
        v.name,
        showsUserInterface: false,
        cancelNotification: true,
      ),
    const AndroidNotificationAction(
      kNoVehicleActionId,
      'No cogí ninguno',
      showsUserInterface: false,
      cancelNotification: true,
    ),
  ];
}

/// Gestiona canales de notificación, servicio en primer plano y confirmación de vehículo.
class NotificationService {
  NotificationService._();

  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  static final StreamController<String> _vehiclePickedController =
      StreamController<String>.broadcast();
  static final StreamController<void> _parkingDismissedController =
      StreamController<void>.broadcast();

  static Stream<String> get onVehiclePicked => _vehiclePickedController.stream;
  static Stream<void> get onParkingDismissed =>
      _parkingDismissedController.stream;

  static bool _initialized = false;

  static Future<void> initialize() async {
    if (kIsWeb || _initialized) return;

    try {
      const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
      const darwinSettings = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );

      await _plugin.initialize(
        settings: const InitializationSettings(
          android: androidSettings,
          iOS: darwinSettings,
        ),
        onDidReceiveNotificationResponse: (response) async {
          await handleActionResponse(response);
        },
        onDidReceiveBackgroundNotificationResponse: notificationTapBackground,
      );

      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin != null) {
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            kTrackingChannelId,
            'Detección en segundo plano',
            description:
                'Notificación silenciosa mientras pinCoche detecta aparcamientos automáticamente.',
            importance: Importance.min,
            playSound: false,
            enableVibration: false,
            showBadge: false,
          ),
        );
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            kParkingPromptChannelId,
            'Confirmación de vehículo aparcado',
            description:
                'Pregunta qué vehículo acabas de aparcar o si no has conducido ninguno.',
            importance: Importance.high,
          ),
        );
      }

      _initialized = true;
    } catch (_) {
      // Ignora plataformas sin implementación nativa de notificaciones (p. ej. tests/desktop).
    }
  }

  static Future<void> showAmbiguousParkingPrompt(
    PendingParkingConfirmation pending,
  ) async {
    if (kIsWeb) return;
    await initialize();
    if (!_initialized) return;

    final copy = buildParkingPromptCopy(pending);
    final actions = buildParkingPromptActions(pending);

    final androidDetails = AndroidNotificationDetails(
      kParkingPromptChannelId,
      'Confirmación de vehículo aparcado',
      channelDescription:
          'Pregunta qué vehículo acabas de aparcar o si no has conducido ninguno.',
      importance: Importance.high,
      priority: Priority.high,
      styleInformation: BigTextStyleInformation(copy.body),
      actions: actions,
    );

    const darwinDetails = DarwinNotificationDetails();

    await _plugin.show(
      id: kParkingPromptNotificationId,
      title: copy.title,
      body: copy.body,
      notificationDetails: NotificationDetails(
        android: androidDetails,
        iOS: darwinDetails,
      ),
      payload: pending.id,
    );
  }

  static Future<void> showAutoParkedNotice(String vehicleName) async {
    if (kIsWeb) return;
    await initialize();
    if (!_initialized) return;
    await _plugin.show(
      id: kParkingPromptNotificationId + 1,
      title: 'Aparcamiento guardado: $vehicleName',
      body: 'Ubicación actualizada para tu grupo familiar.',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          kParkingPromptChannelId,
          'Confirmación de vehículo aparcado',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
        iOS: DarwinNotificationDetails(),
      ),
    );
  }

  static Future<void> cancelAmbiguousPrompt() async {
    if (kIsWeb) return;
    await initialize();
    if (!_initialized) return;
    await _plugin.cancel(id: kParkingPromptNotificationId);
  }

  static Future<void> _updateCachedVehicleLocation({
    required TrackingStorageService storage,
    required String vehicleId,
    required double latitude,
    required double longitude,
  }) async {
    final snapshots = await storage.loadVehicleSnapshots();
    if (snapshots.isEmpty) return;
    final updated = snapshots
        .map(
          (v) => v.id == vehicleId
              ? VehicleSnapshot(
                  id: v.id,
                  name: v.name,
                  colorHex: v.colorHex,
                  iconKey: v.iconKey,
                  lastLatitude: latitude,
                  lastLongitude: longitude,
                )
              : v,
        )
        .toList();
    await storage.saveVehicleSnapshots(updated);
  }

  static Future<void> _notifyBackgroundConfirmationResolved(
    TrackingStorageService storage,
  ) async {
    await storage.clearDetectorResumeWindow();
    if (kIsWeb) return;
    try {
      final bg = FlutterBackgroundService();
      if (await bg.isRunning()) {
        bg.invoke('confirmationResolved');
      }
    } catch (_) {}
  }

  static Future<void> handleActionResponse(
    NotificationResponse response,
  ) async {
    final actionId = response.actionId;
    if (actionId == null) return;

    final storage = TrackingStorageService();

    if (actionId == kNoVehicleActionId) {
      await storage.savePendingConfirmation(null);
      await storage.appendDebugLog(
        'Descartado desde notificación: no se ha cogido ningún vehículo.',
      );
      await _notifyBackgroundConfirmationResolved(storage);
      await cancelAmbiguousPrompt();
      _parkingDismissedController.add(null);
      return;
    }

    if (!actionId.startsWith(kVehicleActionPrefix)) {
      return;
    }

    final vehicleId = actionId.substring(kVehicleActionPrefix.length);
    final pending = await storage.loadPendingConfirmation();
    if (pending == null) {
      await _notifyBackgroundConfirmationResolved(storage);
      await cancelAmbiguousPrompt();
      return;
    }

    final matchedVehicle = pending.candidateVehicles
        .where((v) => v.id == vehicleId)
        .firstOrNull;
    final vehicleName = matchedVehicle?.name ?? 'Vehículo';
    final pendingUpload = PendingParkingUpload(
      id: '${pending.id}_$vehicleId',
      vehicleId: vehicleId,
      vehicleName: vehicleName,
      latitude: pending.latitude,
      longitude: pending.longitude,
      accuracyM: pending.accuracyM,
      source: ParkingSource.auto.value,
      parkedAt: pending.parkedAt,
    );

    await _updateCachedVehicleLocation(
      storage: storage,
      vehicleId: vehicleId,
      latitude: pending.latitude,
      longitude: pending.longitude,
    );

    final ready = await SupabaseService.initialize(isBackgroundIsolate: true);
    final hasSession =
        ready && await SupabaseService.ensureFreshSession(storage: storage);
    if (!hasSession || SupabaseService.client.auth.currentUser == null) {
      if (AppConfig.demoMode) {
        await _notifyBackgroundConfirmationResolved(storage);
        _vehiclePickedController.add(vehicleId);
        return;
      }
      await storage.enqueuePendingUpload(pendingUpload);
      await storage.savePendingConfirmation(null);
      await storage.appendDebugLog(
        'Sin conexión: confirmación guardada en cola local ($vehicleName).',
      );
      await _notifyBackgroundConfirmationResolved(storage);
      await cancelAmbiguousPrompt();
      return;
    }

    // Comprobar si otro familiar ya guardó este aparcamiento antes de insertar.
    try {
      final recentByVehicle = await ParkingRepository().fetchRecentParkings([
        vehicleId,
      ]);
      final flat = recentByVehicle.values.expand((e) => e).toList();
      if (isPendingSatisfiedByParkings(
        pending: pending,
        recentParkings: flat,
      )) {
        await storage.savePendingConfirmation(null);
        await storage.appendDebugLog(
          'Confirmación omitida desde notificación: un familiar ya registró $vehicleName.',
        );
        await _notifyBackgroundConfirmationResolved(storage);
        await cancelAmbiguousPrompt();
        _parkingDismissedController.add(null);
        return;
      }
    } catch (_) {}

    try {
      await ParkingRepository().recordParking(
        vehicleId: vehicleId,
        latitude: pending.latitude,
        longitude: pending.longitude,
        accuracyM: pending.accuracyM,
        source: ParkingSource.auto,
        parkedAt: pending.parkedAt,
      );
      await storage.savePendingConfirmation(null);
      await storage.appendDebugLog(
        'Confirmado desde notificación para vehículo $vehicleId',
      );
      await _notifyBackgroundConfirmationResolved(storage);
      await cancelAmbiguousPrompt();
      _vehiclePickedController.add(vehicleId);
    } catch (e) {
      await storage.enqueuePendingUpload(pendingUpload);
      await storage.savePendingConfirmation(null);
      await storage.appendDebugLog(
        'Sin conexión al confirmar notificación; guardado en cola local ($vehicleName): $e',
      );
      await _notifyBackgroundConfirmationResolved(storage);
      await cancelAmbiguousPrompt();
    }
  }
}
