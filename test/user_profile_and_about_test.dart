import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pincoche/core/config/app_config.dart';
import 'package:pincoche/data/services/tracking_storage_service.dart';
import 'package:pincoche/domain/models/user_avatar.dart';
import 'package:pincoche/ui/core/widgets/user_avatar_picker_dialog.dart';
import 'package:pincoche/ui/core/widgets/user_avatar_widget.dart';
import 'package:pincoche/ui/features/map/widgets/map_drawer.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // PNG mínimo 1x1 válido en memoria para probar previsualización de foto local.
  final samplePngBytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO7+X2kAAAAASUVORK5CYII=',
  );

  test('UserAvatarPreference serializa los 3 modos y persiste en TrackingStorageService', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = TrackingStorageService();

    // Por defecto usa foto de Google.
    final initial = await storage.loadUserAvatar();
    expect(initial.mode, UserAvatarMode.googlePhoto);

    // Guardar icono + color personalizado.
    const iconPref = UserAvatarPreference(
      mode: UserAvatarMode.customIcon,
      iconKey: 'helmet',
      colorHex: '#EA580C',
    );
    await storage.saveUserAvatar(iconPref);
    final loadedIcon = await storage.loadUserAvatar();
    expect(loadedIcon.mode, UserAvatarMode.customIcon);
    expect(loadedIcon.iconKey, 'helmet');
    expect(loadedIcon.colorHex, '#EA580C');

    // Guardar foto local.
    final photoPref = UserAvatarPreference(
      mode: UserAvatarMode.customPhoto,
      photoBase64: base64Encode(samplePngBytes),
    );
    await storage.saveUserAvatar(photoPref);
    final loadedPhoto = await storage.loadUserAvatar();
    expect(loadedPhoto.mode, UserAvatarMode.customPhoto);
    expect(loadedPhoto.photoBase64, isNotNull);

    // Limpiar sesión también borra el avatar local.
    await storage.clearUserData();
    final cleared = await storage.loadUserAvatar();
    expect(cleared.mode, UserAvatarMode.googlePhoto);
    expect(cleared.photoBase64, isNull);
  });

  testWidgets('UserAvatarWidget renderiza icono personalizado, foto local y fallback si base64 falla', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: UserAvatarWidget(
            preference: UserAvatarPreference(
              mode: UserAvatarMode.customIcon,
              iconKey: 'bolt',
              colorHex: '#7C3AED',
            ),
            displayName: 'Elena',
            radius: 20,
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.bolt_rounded), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UserAvatarWidget(
            preference: UserAvatarPreference(
              mode: UserAvatarMode.customPhoto,
              photoBase64: base64Encode(samplePngBytes),
            ),
            displayName: 'Elena',
            radius: 20,
          ),
        ),
      ),
    );
    expect(find.byType(Image), findsOneWidget);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: UserAvatarWidget(
            preference: UserAvatarPreference(
              mode: UserAvatarMode.customPhoto,
              photoBase64: 'not-valid-base64!!!',
            ),
            displayName: 'Elena',
            radius: 20,
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.person_rounded), findsOneWidget);
  });

  testWidgets('UserAvatarPickerDialog permite personalizar icono+color y elegir foto local', (
    WidgetTester tester,
  ) async {
    UserAvatarPreference? saved;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  saved = await showDialog<UserAvatarPreference>(
                    context: context,
                    builder: (_) => UserAvatarPickerDialog(
                      initialPreference: const UserAvatarPreference(),
                      displayName: 'Elena',
                      onPickPhotoBytes: () async =>
                          Uint8List.fromList(samplePngBytes),
                    ),
                  );
                },
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      ),
    );

    // 1. Personalizar icono y color
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Piloto'));
    await tester.tap(find.byTooltip('Piloto'));
    await tester.pump();
    await tester.ensureVisible(find.text('Guardar'));
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    expect(saved?.mode, UserAvatarMode.customIcon);
    expect(saved?.iconKey, 'helmet');

    // 2. Elegir foto local desde dispositivo (simulada)
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Foto local'));
    await tester.tap(find.text('Foto local'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Guardar'));
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    expect(saved?.mode, UserAvatarMode.customPhoto);
    expect(saved?.photoBase64, base64Encode(samplePngBytes));
  });

  testWidgets('MapDrawer muestra pie con versión 0.2.0, desarrollador Blaucel, De viaje (pausado) y diálogo Acerca de', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MapDrawer(
            activeGroupName: 'Familia',
            selectedVehicle: null,
            showHistoryPins: true,
            isPaused: false,
            isListeningRealGps: false,
            showGpsTesterOption: false,
            showGpsTester: false,
            appVersion: AppConfig.defaultVersion,
            onToggleHistoryPins: () {},
            onOpenHistory: () {},
            onRefreshParkings: () {},
            onTogglePrivacyPause: () {},
            onRequestOrEnableGps: () {},
            onToggleGpsTester: () {},
            onOpenGroupManagement: () {},
            onScanQr: () {},
          ),
        ),
      ),
    );

    expect(find.text('De viaje (pausado)'), findsOneWidget);
    expect(find.text('pinCoche · v0.2.0'), findsOneWidget);
    expect(find.text('Desarrollado por Blaucel'), findsOneWidget);

    await tester.tap(find.text('pinCoche · v0.2.0'));
    await tester.pumpAndSettle();

    expect(find.text('Versión 0.2.0'), findsOneWidget);
    expect(find.text('Desarrollado por Blaucel'), findsNWidgets(2));
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();

    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('version: 0.2.0+2'));
  });
}
