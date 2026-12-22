import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_activity_recognition/flutter_activity_recognition.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/config/app_config.dart';
import '../../../data/services/tracking_storage_service.dart';

/// Diálogo de divulgación destacada exigido por Google Play antes de pedir
/// permisos de ubicación en segundo plano (`ACCESS_BACKGROUND_LOCATION`).
class LocationDisclosureDialog extends StatelessWidget {
  const LocationDisclosureDialog({super.key});

  static Future<bool> showAndRequestPermissions(BuildContext context) async {
    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const LocationDisclosureDialog(),
    );
    if (accepted != true) return false;

    if (kIsWeb || AppConfig.demoMode) {
      try {
        var permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
        }
      } catch (_) {}
      return true;
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      await openAppSettings();
      return false;
    }

    if (permission == LocationPermission.whileInUse) {
      await Permission.locationAlways.request();
    }

    await Permission.notification.request();

    try {
      var actPerm = await FlutterActivityRecognition.instance.checkPermission();
      if (actPerm != ActivityPermission.GRANTED) {
        actPerm = await FlutterActivityRecognition.instance.requestPermission();
      }
      await TrackingStorageService().setActivityRecognitionGranted(
        actPerm == ActivityPermission.GRANTED,
      );
    } catch (_) {
      final status = await Permission.activityRecognition.status;
      await TrackingStorageService().setActivityRecognitionGranted(
        status.isGranted || status.isLimited,
      );
    }

    final finalPerm = await Geolocator.checkPermission();
    return finalPerm == LocationPermission.whileInUse ||
        finalPerm == LocationPermission.always;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      icon: const Icon(Icons.location_on_rounded, size: 36),
      title: const Text('Uso de ubicación en segundo plano'),
      content: const SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'pinCoche recopila datos de ubicación incluso cuando la app está cerrada o en segundo plano para detectar automáticamente cuándo empiezas a conducir tu coche y guardar dónde queda aparcado.',
            ),
            SizedBox(height: 12),
            Text(
              '• Solo se guarda la coordenada final de aparcamiento asociada al vehículo (máximo los últimos 5 estacionamientos).',
            ),
            SizedBox(height: 6),
            Text(
              '• Tu recorrido en tiempo real nunca se comparte ni se almacena.',
            ),
            SizedBox(height: 6),
            Text(
              '• Puedes pausar el rastreo en cualquier momento con el botón «De viaje (pausado)».',
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Ahora no'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          style: FilledButton.styleFrom(
            backgroundColor: theme.colorScheme.primary,
          ),
          child: const Text('Aceptar y configurar'),
        ),
      ],
    );
  }
}
