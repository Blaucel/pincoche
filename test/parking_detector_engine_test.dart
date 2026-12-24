import 'package:flutter_test/flutter_test.dart';
import 'package:pincoche/domain/models/family_group.dart';
import 'package:pincoche/domain/models/parking_detection.dart';
import 'package:pincoche/domain/use_cases/parking_detector_engine.dart';

void main() {
  final t0 = DateTime.utc(2026, 12, 4, 10, 0, 0);

  LocationSample sampleAt({
    required double lat,
    required double lon,
    required double speedMps,
    required int secondsOffset,
    double accuracyM = 8.0,
  }) {
    return LocationSample(
      latitude: lat,
      longitude: lon,
      speedMps: speedMps,
      accuracyM: accuracyM,
      timestamp: t0.add(Duration(seconds: secondsOffset)),
    );
  }

  group('ParkingDetectorEngine', () {
    test('detects full trip and confirms auto parking for a single vehicle', () {
      final engine = ParkingDetectorEngine();
      final vehicles = [
        const VehicleSnapshot(
          id: 'car-1',
          name: 'Golf Gris',
          colorHex: '#0D9488',
          lastLatitude: 40.416800,
          lastLongitude: -3.703800,
        ),
      ];

      // 1. Usuario lejos del coche
      var effect = engine.processSample(
        sample: sampleAt(
          lat: 40.420000,
          lon: -3.703800,
          speedMps: 1.2,
          secondsOffset: 0,
        ),
        vehicles: vehicles,
      );
      expect(effect, isA<TrackerNoEffect>());
      expect(engine.state, ParkingTrackerState.idleAway);

      // 2. Se acerca al coche (< 100 m)
      effect = engine.processSample(
        sample: sampleAt(
          lat: 40.416850,
          lon: -3.703800,
          speedMps: 1.1,
          secondsOffset: 20,
        ),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.nearVehicle);

      // 3. Empieza a conducir (> 12 km/h) durante >= 15 s
      effect = engine.processSample(
        sample: sampleAt(
          lat: 40.417000,
          lon: -3.703800,
          speedMps: 6.5,
          secondsOffset: 30,
        ),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.nearVehicle);

      effect = engine.processSample(
        sample: sampleAt(
          lat: 40.418200,
          lon: -3.703800,
          speedMps: 11.0,
          secondsOffset: 46,
        ),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.driving);

      // 4. Llega al destino y se detiene (<= 5 km/h)
      const destLat = 40.430000;
      const destLon = -3.710000;
      effect = engine.processSample(
        sample: sampleAt(
          lat: destLat,
          lon: destLon,
          speedMps: 4.5,
          secondsOffset: 120,
        ),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.driving);

      effect = engine.processSample(
        sample: sampleAt(
          lat: destLat,
          lon: destLon,
          speedMps: 0.4,
          secondsOffset: 125,
        ),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.parkingCandidate);

      // 5. Tras 100 s caminando cerca, pide confirmación por si iba en bus o con otra persona
      effect = engine.processSample(
        sample: sampleAt(
          lat: destLat + 0.0001,
          lon: destLon,
          speedMps: 1.0,
          secondsOffset: 225,
        ),
        vehicles: vehicles,
        motionHint: MotionHint.walking,
      );

      expect(effect, isA<TrackerAmbiguousParkEffect>());
      final pending = (effect as TrackerAmbiguousParkEffect).confirmation;
      expect(pending.isSingleVehicle, isTrue);
      expect(pending.promptTitle, 'Se va a establecer un nuevo aparcamiento');
      expect(pending.candidateVehicles.single.id, 'car-1');
      expect(pending.latitude, closeTo(destLat, 1e-6));
      expect(pending.longitude, closeTo(destLon, 1e-6));
      expect(engine.state, ParkingTrackerState.idleAway);
    });

    test('auto-parks without prompt when requireConfirmationForSingleVehicle is false', () {
      final engine = ParkingDetectorEngine(
        config: const ParkingDetectorConfig(
          requireConfirmationForSingleVehicle: false,
        ),
      );
      final vehicles = [
        const VehicleSnapshot(
          id: 'car-1',
          name: 'Golf Gris',
          colorHex: '#0D9488',
          lastLatitude: 40.416800,
          lastLongitude: -3.703800,
        ),
      ];

      engine.processSample(
        sample: sampleAt(lat: 40.416850, lon: -3.703800, speedMps: 1.1, secondsOffset: 0),
        vehicles: vehicles,
      );
      engine.processSample(
        sample: sampleAt(lat: 40.417000, lon: -3.703800, speedMps: 6.5, secondsOffset: 10),
        vehicles: vehicles,
      );
      engine.processSample(
        sample: sampleAt(lat: 40.418200, lon: -3.703800, speedMps: 11.0, secondsOffset: 26),
        vehicles: vehicles,
      );
      const destLat = 40.430000;
      const destLon = -3.710000;
      engine.processSample(
        sample: sampleAt(lat: destLat, lon: destLon, speedMps: 0.4, secondsOffset: 100),
        vehicles: vehicles,
      );
      final effect = engine.processSample(
        sample: sampleAt(lat: destLat + 0.0001, lon: destLon, speedMps: 1.0, secondsOffset: 205),
        vehicles: vehicles,
        motionHint: MotionHint.walking,
      );

      expect(effect, isA<TrackerAutoParkedEffect>());
      final parked = effect as TrackerAutoParkedEffect;
      expect(parked.vehicleId, 'car-1');
      expect(parked.latitude, closeTo(destLat, 1e-6));
      expect(parked.longitude, closeTo(destLon, 1e-6));
    });

    test('does not falsely park at a red light and resumes driving', () {
      final engine = ParkingDetectorEngine();
      final vehicles = [
        const VehicleSnapshot(
          id: 'car-1',
          name: 'Coche',
          colorHex: '#0D9488',
          lastLatitude: 40.4168,
          lastLongitude: -3.7038,
        ),
      ];

      // Entra cerca del coche y arranca
      engine.processSample(
        sample: sampleAt(lat: 40.4168, lon: -3.7038, speedMps: 0.5, secondsOffset: 0),
        vehicles: vehicles,
      );
      engine.processSample(
        sample: sampleAt(lat: 40.4170, lon: -3.7038, speedMps: 8.0, secondsOffset: 5),
        vehicles: vehicles,
      );
      engine.processSample(
        sample: sampleAt(lat: 40.4185, lon: -3.7038, speedMps: 10.0, secondsOffset: 22),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.driving);

      // Semáforo en rojo durante 20 segundos
      engine.processSample(
        sample: sampleAt(lat: 40.4200, lon: -3.7038, speedMps: 0.0, secondsOffset: 40),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.parkingCandidate);

      var effect = engine.processSample(
        sample: sampleAt(lat: 40.4200, lon: -3.7038, speedMps: 0.0, secondsOffset: 60),
        vehicles: vehicles,
      );
      expect(effect, isA<TrackerNoEffect>());

      // Semáforo cambia a verde y vuelve a acelerar
      effect = engine.processSample(
        sample: sampleAt(lat: 40.4210, lon: -3.7038, speedMps: 9.0, secondsOffset: 68),
        vehicles: vehicles,
      );
      expect(effect, isA<TrackerNoEffect>());
      expect(engine.state, ParkingTrackerState.driving);
    });

    test('walks away from car without triggering driving', () {
      final engine = ParkingDetectorEngine();
      final vehicles = [
        const VehicleSnapshot(
          id: 'car-1',
          name: 'Coche',
          colorHex: '#0D9488',
          lastLatitude: 40.4168,
          lastLongitude: -3.7038,
        ),
      ];

      engine.processSample(
        sample: sampleAt(lat: 40.4168, lon: -3.7038, speedMps: 1.2, secondsOffset: 0),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.nearVehicle);

      // Se aleja > 180 m caminando a 4.5 km/h (1.25 m/s)
      final effect = engine.processSample(
        sample: sampleAt(lat: 40.4190, lon: -3.7038, speedMps: 1.25, secondsOffset: 180),
        vehicles: vehicles,
      );
      expect(effect, isA<TrackerNoEffect>());
      expect(engine.state, ParkingTrackerState.idleAway);
    });

    test('prompts user when multiple vehicles are parked in the same area', () {
      final engine = ParkingDetectorEngine();
      final vehicles = [
        const VehicleSnapshot(
          id: 'car-a',
          name: 'Golf',
          colorHex: '#0D9488',
          lastLatitude: 40.41680,
          lastLongitude: -3.70380,
        ),
        const VehicleSnapshot(
          id: 'car-b',
          name: 'Polo',
          colorHex: '#2563EB',
          lastLatitude: 40.41685,
          lastLongitude: -3.70385,
        ),
      ];

      engine.processSample(
        sample: sampleAt(lat: 40.41682, lon: -3.70382, speedMps: 0.8, secondsOffset: 0),
        vehicles: vehicles,
      );
      engine.processSample(
        sample: sampleAt(lat: 40.41700, lon: -3.70382, speedMps: 7.0, secondsOffset: 5),
        vehicles: vehicles,
      );
      engine.processSample(
        sample: sampleAt(lat: 40.41850, lon: -3.70382, speedMps: 10.0, secondsOffset: 22),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.driving);

      engine.processSample(
        sample: sampleAt(lat: 40.43100, lon: -3.71100, speedMps: 0.2, secondsOffset: 100),
        vehicles: vehicles,
      );
      final effect = engine.processSample(
        sample: sampleAt(lat: 40.43100, lon: -3.71100, speedMps: 0.0, secondsOffset: 405),
        vehicles: vehicles,
      );

      expect(effect, isA<TrackerAmbiguousParkEffect>());
      final ambiguous = effect as TrackerAmbiguousParkEffect;
      expect(
        ambiguous.confirmation.candidateVehicles.map((v) => v.id),
        containsAll(['car-a', 'car-b']),
      );
    });

    test('ignores noisy GPS fixes and preserves state across JSON serialization', () {
      final engine = ParkingDetectorEngine();
      final vehicles = [
        const VehicleSnapshot(
          id: 'car-1',
          name: 'Coche',
          colorHex: '#0D9488',
          lastLatitude: 40.4168,
          lastLongitude: -3.7038,
        ),
      ];

      // Salto con baja precisión (> 250 m) debe ignorarse
      engine.processSample(
        sample: sampleAt(
          lat: 40.4168,
          lon: -3.7038,
          speedMps: 1.0,
          secondsOffset: 0,
          accuracyM: 280.0,
        ),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.idleAway);

      // Muestra precisa entra en nearVehicle y serializa
      engine.processSample(
        sample: sampleAt(lat: 40.4168, lon: -3.7038, speedMps: 1.0, secondsOffset: 5),
        vehicles: vehicles,
      );
      final snapshotJson = engine.toJson();

      final restored = ParkingDetectorEngine();
      restored.restoreFromJson(snapshotJson);
      expect(restored.state, ParkingTrackerState.nearVehicle);
      expect(restored.candidateVehicles.length, 1);
    });

    test('accepts 150m lowPower fix near vehicle and 250m garage exit wake with IN_VEHICLE', () {
      final engine = ParkingDetectorEngine();
      final vehicles = [
        const VehicleSnapshot(
          id: 'car-1',
          name: 'Golf Gris',
          colorHex: '#0D9488',
          lastLatitude: 40.41680,
          lastLongitude: -3.70380,
        ),
      ];

      // 1. Modo ahorro en idleAway con precisión 120 m sí entra en nearVehicle
      engine.processSample(
        sample: sampleAt(
          lat: 40.41695,
          lon: -3.70380,
          speedMps: 1.1,
          secondsOffset: 0,
          accuracyM: 120.0,
        ),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.nearVehicle);

      // 2. Despertar de garaje con precisión 220 m si va en coche a 20 km/h a 200 m
      final engine2 = ParkingDetectorEngine();
      engine2.processSample(
        sample: sampleAt(
          lat: 40.41860, // ~200 m
          lon: -3.70380,
          speedMps: 5.5,
          secondsOffset: 0,
          accuracyM: 220.0,
        ),
        vehicles: vehicles,
        motionHint: MotionHint.inVehicle,
      );
      expect(engine2.state, ParkingTrackerState.nearVehicle);

      engine2.processSample(
        sample: sampleAt(
          lat: 40.41980,
          lon: -3.70380,
          speedMps: 8.5,
          secondsOffset: 16,
          accuracyM: 12.0,
        ),
        vehicles: vehicles,
        motionHint: MotionHint.inVehicle,
      );
      expect(engine2.state, ParkingTrackerState.driving);
    });

    test('computes hybrid speed when Android reports speedMps = 0 and tolerates traffic jam 12 km/h', () {
      final engine = ParkingDetectorEngine();
      final vehicles = [
        const VehicleSnapshot(
          id: 'car-1',
          name: 'Golf Gris',
          colorHex: '#0D9488',
          lastLatitude: 40.41680,
          lastLongitude: -3.70380,
        ),
      ];

      // Cerca del coche con speed=0
      engine.processSample(
        sample: sampleAt(lat: 40.41680, lon: -3.70380, speedMps: 0.0, secondsOffset: 0),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.nearVehicle);

      // Se desplaza ~90 m en 10 s (~9 m/s) aunque speedMps siga llegando a 0.0
      engine.processSample(
        sample: sampleAt(lat: 40.41761, lon: -3.70380, speedMps: 0.0, secondsOffset: 10),
        vehicles: vehicles,
      );
      // Otros 170 m en 16 s (~10.6 m/s) -> confirma conducción por cálculo híbrido
      engine.processSample(
        sample: sampleAt(lat: 40.41914, lon: -3.70380, speedMps: 0.0, secondsOffset: 26),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.driving);

      // Parada de 2 minutos en atasco/semáforo sin caminar
      engine.processSample(
        sample: sampleAt(lat: 40.42200, lon: -3.70380, speedMps: 0.2, secondsOffset: 60),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.parkingCandidate);

      final stillStopped = engine.processSample(
        sample: sampleAt(lat: 40.42200, lon: -3.70380, speedMps: 0.0, secondsOffset: 180),
        vehicles: vehicles,
      );
      expect(stillStopped, isA<TrackerNoEffect>());
      expect(engine.state, ParkingTrackerState.parkingCandidate);

      // Intervalo lento de atasco a 12 km/h (~3.3 m/s) vuelve a driving
      final jamResume = engine.processSample(
        sample: sampleAt(lat: 40.42250, lon: -3.70380, speedMps: 3.3, secondsOffset: 195),
        vehicles: vehicles,
      );
      expect(jamResume, isA<TrackerNoEffect>());
      expect(engine.state, ParkingTrackerState.driving);
    });

    test('watchdog confirms after 5 min inside garage and 15-min resume window cancels prompt', () {
      final engine = ParkingDetectorEngine();
      final vehicles = [
        const VehicleSnapshot(
          id: 'car-1',
          name: 'Golf Gris',
          colorHex: '#0D9488',
          lastLatitude: 40.41680,
          lastLongitude: -3.70380,
        ),
      ];

      engine.processSample(
        sample: sampleAt(lat: 40.41680, lon: -3.70380, speedMps: 0.5, secondsOffset: 0),
        vehicles: vehicles,
      );
      engine.processSample(
        sample: sampleAt(lat: 40.41700, lon: -3.70380, speedMps: 7.0, secondsOffset: 5),
        vehicles: vehicles,
      );
      engine.processSample(
        sample: sampleAt(lat: 40.41850, lon: -3.70380, speedMps: 10.0, secondsOffset: 22),
        vehicles: vehicles,
      );

      // Entra en garaje sin caminar y dejan de llegar muestras GPS
      const destLat = 40.42800;
      const destLon = -3.70900;
      engine.processSample(
        sample: sampleAt(lat: destLat, lon: destLon, speedMps: 0.2, secondsOffset: 80),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.parkingCandidate);

      // A los 3 min aún espera; a los 5 min el watchdog dispara el aviso
      expect(
        engine.evaluateStationaryTimeout(t0.add(const Duration(seconds: 260))),
        isA<TrackerNoEffect>(),
      );
      final timedOut = engine.evaluateStationaryTimeout(
        t0.add(const Duration(seconds: 380)),
      );
      expect(timedOut, isA<TrackerAmbiguousParkEffect>());
      expect(engine.state, ParkingTrackerState.idleAway);

      // Si antes de 15 min vuelve a conducir >= 15 km/h durante 20 s sin responder al aviso, reanuda viaje
      engine.processSample(
        sample: sampleAt(lat: destLat + 0.0005, lon: destLon, speedMps: 5.0, secondsOffset: 500),
        vehicles: vehicles,
      );
      final resumed = engine.processSample(
        sample: sampleAt(lat: destLat + 0.0020, lon: destLon, speedMps: 7.0, secondsOffset: 522),
        vehicles: vehicles,
      );
      expect(resumed, isA<TrackerResumeTripEffect>());
      expect(engine.state, ParkingTrackerState.driving);
      expect(engine.candidateVehicles.single.id, 'car-1');

      // Si el usuario descarta/confirma explícitamente, clearResumeWindow impide falsa reanudación
      engine.processSample(
        sample: sampleAt(lat: 40.43500, lon: -3.71500, speedMps: 0.2, secondsOffset: 600),
        vehicles: vehicles,
      );
      engine.evaluateStationaryTimeout(t0.add(const Duration(seconds: 905)));
      engine.clearResumeWindow();

      engine.processSample(
        sample: sampleAt(lat: 40.43600, lon: -3.71600, speedMps: 6.0, secondsOffset: 950),
        vehicles: vehicles,
      );
      final afterClear = engine.processSample(
        sample: sampleAt(lat: 40.43750, lon: -3.71700, speedMps: 7.0, secondsOffset: 975),
        vehicles: vehicles,
      );
      expect(afterClear, isA<TrackerNoEffect>());
      expect(engine.state, ParkingTrackerState.idleAway);
    });

    test('triggers signal-loss parking before garage entry while driving', () {
      final engine = ParkingDetectorEngine();
      final vehicles = [
        const VehicleSnapshot(
          id: 'car-1',
          name: 'Golf Gris',
          colorHex: '#0D9488',
          lastLatitude: 40.41680,
          lastLongitude: -3.70380,
        ),
      ];

      engine.processSample(
        sample: sampleAt(lat: 40.41680, lon: -3.70380, speedMps: 1.0, secondsOffset: 0),
        vehicles: vehicles,
      );
      engine.processSample(
        sample: sampleAt(lat: 40.41700, lon: -3.70380, speedMps: 6.5, secondsOffset: 5),
        vehicles: vehicles,
      );
      engine.processSample(
        sample: sampleAt(lat: 40.41840, lon: -3.70380, speedMps: 8.5, secondsOffset: 20),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.driving);

      // Baja directo al garaje subterráneo sin llegar a enviar velocidad 0
      const rampLat = 40.42210;
      const rampLon = -3.70520;
      engine.processSample(
        sample: sampleAt(lat: rampLat, lon: rampLon, speedMps: 5.0, secondsOffset: 60),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.driving);

      // Con movimiento WALKING y 75 s sin señal GPS confirma usando la entrada del garaje
      final early = engine.evaluateStationaryTimeout(
        t0.add(const Duration(seconds: 100)),
        motionHint: MotionHint.walking,
      );
      expect(early, isA<TrackerNoEffect>());

      final lost = engine.evaluateStationaryTimeout(
        t0.add(const Duration(seconds: 140)),
        motionHint: MotionHint.walking,
      );
      expect(lost, isA<TrackerAmbiguousParkEffect>());
      final conf = (lost as TrackerAmbiguousParkEffect).confirmation;
      expect(conf.latitude, closeTo(rampLat, 1e-6));
      expect(conf.locationNote, contains('garaje'));
      expect(engine.state, ParkingTrackerState.idleAway);
    });

    test('tryAttachRetroactiveTrip catches driver handoff from 3-min trail', () {
      final engine = ParkingDetectorEngine();
      // Caché atrasada: el coche figuraba lejos hasta que se refresca
      final stale = [
        const VehicleSnapshot(
          id: 'car-1',
          name: 'Golf Gris',
          colorHex: '#0D9488',
          lastLatitude: 40.45000,
          lastLongitude: -3.75000,
        ),
      ];

      engine.processSample(
        sample: sampleAt(lat: 40.41680, lon: -3.70380, speedMps: 1.2, secondsOffset: 0),
        vehicles: stale,
      );
      engine.processSample(
        sample: sampleAt(lat: 40.41780, lon: -3.70380, speedMps: 8.0, secondsOffset: 45),
        vehicles: stale,
      );
      expect(engine.state, ParkingTrackerState.idleAway);

      // Al actualizar caché vemos que tu pareja lo había dejado en 40.41682
      final fresh = [
        const VehicleSnapshot(
          id: 'car-1',
          name: 'Golf Gris',
          colorHex: '#0D9488',
          lastLatitude: 40.41682,
          lastLongitude: -3.70382,
        ),
      ];
      final attached = engine.tryAttachRetroactiveTrip(
        vehicles: fresh,
        motionHint: MotionHint.inVehicle,
        now: t0.add(const Duration(seconds: 50)),
      );
      expect(attached, isTrue);
      expect(engine.state, ParkingTrackerState.driving);
      expect(engine.candidateVehicles.single.id, 'car-1');
    });

    test('short urban trip with brief red light enters driving inside 30s window', () {
      final engine = ParkingDetectorEngine();
      final vehicles = [
        const VehicleSnapshot(
          id: 'car-1',
          name: 'Golf Gris',
          colorHex: '#0D9488',
          lastLatitude: 40.41680,
          lastLongitude: -3.70380,
        ),
      ];

      engine.processSample(
        sample: sampleAt(lat: 40.41680, lon: -3.70380, speedMps: 0.8, secondsOffset: 0),
        vehicles: vehicles,
      );
      engine.processSample(
        sample: sampleAt(lat: 40.41690, lon: -3.70380, speedMps: 4.5, secondsOffset: 4),
        vehicles: vehicles,
      );
      engine.processSample(
        sample: sampleAt(lat: 40.41715, lon: -3.70380, speedMps: 4.5, secondsOffset: 11),
        vehicles: vehicles,
      );
      // Micro-parada en cruce
      engine.processSample(
        sample: sampleAt(lat: 40.41716, lon: -3.70380, speedMps: 0.3, secondsOffset: 16),
        vehicles: vehicles,
      );
      // Vuelve a arrancar a > 12 km/h dentro de los 30s -> acumula >= 12s y entra en driving
      engine.processSample(
        sample: sampleAt(lat: 40.41735, lon: -3.70380, speedMps: 4.2, secondsOffset: 24),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.driving);
    });

    test('prevents quick errand prompt at 50s and prevents sidewalk pin drift', () {
      final engine = ParkingDetectorEngine();
      final vehicles = [
        const VehicleSnapshot(
          id: 'car-1',
          name: 'Golf Gris',
          colorHex: '#0D9488',
          lastLatitude: 40.41680,
          lastLongitude: -3.70380,
        ),
      ];

      engine.processSample(
        sample: sampleAt(lat: 40.41680, lon: -3.70380, speedMps: 0.5, secondsOffset: 0),
        vehicles: vehicles,
      );
      engine.processSample(
        sample: sampleAt(lat: 40.41700, lon: -3.70380, speedMps: 7.0, secondsOffset: 5),
        vehicles: vehicles,
      );
      engine.processSample(
        sample: sampleAt(lat: 40.41840, lon: -3.70380, speedMps: 9.0, secondsOffset: 20),
        vehicles: vehicles,
      );

      const parkedLat = 40.42500;
      const parkedLon = -3.70800;
      engine.processSample(
        sample: sampleAt(
          lat: parkedLat,
          lon: parkedLon,
          speedMps: 0.3,
          secondsOffset: 80,
          accuracyM: 6.0,
        ),
        vehicles: vehicles,
      );

      // Caminar 20 m por la acera y pararse en un semáforo/gasolinera 50 s NO dispara todavía ni arrastra el pin
      final errand = engine.processSample(
        sample: sampleAt(
          lat: parkedLat + 0.00018, // ~20 m
          lon: parkedLon,
          speedMps: 0.2,
          secondsOffset: 130,
          accuracyM: 4.0,
        ),
        vehicles: vehicles,
        motionHint: MotionHint.walking,
      );
      expect(errand, isA<TrackerNoEffect>());

      // Al alejarse >= 50 m durante >= 60 s sí confirma conservando el punto exacto del coche (40.42500)
      final confirmed = engine.processSample(
        sample: sampleAt(
          lat: parkedLat + 0.00060, // ~67 m
          lon: parkedLon,
          speedMps: 1.2,
          secondsOffset: 145,
          accuracyM: 6.0,
        ),
        vehicles: vehicles,
        motionHint: MotionHint.walking,
      );
      expect(confirmed, isA<TrackerAmbiguousParkEffect>());
      final conf = (confirmed as TrackerAmbiguousParkEffect).confirmation;
      expect(conf.latitude, closeTo(parkedLat, 1e-6));
    });

    test('Bluetooth binding isolates vehicle from GPS bus noise and confirms on disconnect', () {
      final engine = ParkingDetectorEngine();
      final vehicles = [
        const VehicleSnapshot(
          id: 'car-bt',
          name: 'Seat León BT',
          colorHex: '#2563EB',
          lastLatitude: 40.41680,
          lastLongitude: -3.70380,
          bluetoothAddress: 'AA:BB:CC:11:22:33',
          bluetoothName: 'SEAT_BT',
        ),
      ];

      // 1. Pasa al lado del coche en autobús SIN conectarse el Bluetooth -> ignorado
      engine.processSample(
        sample: sampleAt(lat: 40.41680, lon: -3.70380, speedMps: 1.0, secondsOffset: 0),
        vehicles: vehicles,
        bluetoothMonitoringActive: true,
      );
      engine.processSample(
        sample: sampleAt(lat: 40.41710, lon: -3.70380, speedMps: 8.5, secondsOffset: 5),
        vehicles: vehicles,
        bluetoothMonitoringActive: true,
      );
      engine.processSample(
        sample: sampleAt(lat: 40.41850, lon: -3.70380, speedMps: 10.0, secondsOffset: 20),
        vehicles: vehicles,
        bluetoothMonitoringActive: true,
      );
      expect(engine.state, ParkingTrackerState.idleAway);

      // 2. Se conecta por Bluetooth -> pasa a driving de inmediato
      var btEffect = engine.processBluetoothState(
        btState: const BluetoothRuntimeState(
          connectedAddresses: {'aa:bb:cc:11:22:33'},
        ),
        vehicles: vehicles,
        now: t0.add(const Duration(seconds: 30)),
      );
      expect(btEffect, isA<TrackerNoEffect>());
      expect(engine.state, ParkingTrackerState.driving);
      expect(engine.hasActiveBluetoothTrip, isTrue);

      // Graba coordenadas dentro del coche
      const stopLat = 40.44000;
      const stopLon = -3.72000;
      engine.processSample(
        sample: sampleAt(lat: stopLat, lon: stopLon, speedMps: 4.5, secondsOffset: 90),
        vehicles: vehicles,
        bluetoothMonitoringActive: true,
      );

      // 3. Se desconecta el Bluetooth -> confirma tras 15 s
      btEffect = engine.processBluetoothState(
        btState: BluetoothRuntimeState(
          connectedAddresses: const {},
          lastDisconnectedAddress: 'aa:bb:cc:11:22:33',
          lastDisconnectedAt: t0.add(const Duration(seconds: 95)),
        ),
        vehicles: vehicles,
        now: t0.add(const Duration(seconds: 112)),
      );
      expect(btEffect, isA<TrackerAmbiguousParkEffect>());
      final conf = (btEffect as TrackerAmbiguousParkEffect).confirmation;
      expect(conf.candidateVehicles.single.id, 'car-bt');
      expect(conf.latitude, closeTo(stopLat, 1e-6));
      expect(conf.locationNote, contains('Bluetooth'));
      expect(engine.hasActiveBluetoothTrip, isFalse);
    });

    test('PendingParkingConfirmation expires after 3 hours', () {
      final old = PendingParkingConfirmation(
        id: 'old-1',
        latitude: 40.4,
        longitude: -3.7,
        accuracyM: 8.0,
        parkedAt: t0,
        candidateVehicles: const [],
      );
      expect(old.isExpired(now: t0.add(const Duration(hours: 2))), isFalse);
      expect(old.isExpired(now: t0.add(const Duration(hours: 4))), isTrue);
    });

    test('ignores isolated 13 km/h spike and noisy ±21 m house bounce preserving ±4 m stop anchor', () {
      final engine = ParkingDetectorEngine();
      final vehicles = [
        const VehicleSnapshot(
          id: 'car-1',
          name: 'Toyota Auris',
          colorHex: '#111827',
          lastLatitude: 39.50000,
          lastLongitude: 2.75000,
        ),
      ];

      // Arranca viaje desde cerca del coche
      engine.processSample(
        sample: sampleAt(
          lat: 39.50005,
          lon: 2.75000,
          speedMps: 1.0,
          secondsOffset: 0,
          accuracyM: 4.0,
        ),
        vehicles: vehicles,
      );
      engine.processSample(
        sample: sampleAt(
          lat: 39.50030,
          lon: 2.75000,
          speedMps: 6.0,
          secondsOffset: 5,
          accuracyM: 4.0,
        ),
        vehicles: vehicles,
      );
      engine.processSample(
        sample: sampleAt(
          lat: 39.50150,
          lon: 2.75000,
          speedMps: 8.0,
          secondsOffset: 20,
          accuracyM: 4.0,
        ),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.driving);

      // Parada real precisa (±4 m)
      const realParkLat = 39.53500;
      const realParkLon = 2.76500;
      engine.processSample(
        sample: sampleAt(
          lat: realParkLat,
          lon: realParkLon,
          speedMps: 0.5,
          secondsOffset: 100,
          accuracyM: 4.0,
        ),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.parkingCandidate);

      // Un único pico GPS a 13 km/h (3.5 m/s, ±12 m) y salto a casa (±21 m) 4 s después NO debe reiniciar la parada
      engine.processSample(
        sample: sampleAt(
          lat: realParkLat + 0.00018, // ~20 m
          lon: realParkLon,
          speedMps: 3.5,
          secondsOffset: 300,
          accuracyM: 12.0,
        ),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.parkingCandidate);

      engine.processSample(
        sample: sampleAt(
          lat: realParkLat + 0.00022,
          lon: realParkLon,
          speedMps: 0.0,
          secondsOffset: 304,
          accuracyM: 21.0,
        ),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.parkingCandidate);

      // Confirmación tras 5 min desde la parada real -> conserva coordenadas de ±4 m
      final confirmed = engine.evaluateStationaryTimeout(
        t0.add(const Duration(seconds: 405)),
      );
      expect(confirmed, isA<TrackerAmbiguousParkEffect>());
      final conf = (confirmed as TrackerAmbiguousParkEffect).confirmation;
      expect(conf.latitude, closeTo(realParkLat, 1e-6));
      expect(conf.accuracyM, 4.0);
    });

    test('resumes driving from parkingCandidate when slow motion persists >= 8 s and prefers crisp lastDrivingSample over ±21 m stop', () {
      final engine = ParkingDetectorEngine();
      final vehicles = [
        const VehicleSnapshot(
          id: 'car-1',
          name: 'Toyota Auris',
          colorHex: '#111827',
          lastLatitude: 39.50000,
          lastLongitude: 2.75000,
        ),
      ];

      engine.processSample(
        sample: sampleAt(lat: 39.50002, lon: 2.75000, speedMps: 0.8, secondsOffset: 0, accuracyM: 4.0),
        vehicles: vehicles,
      );
      engine.processSample(
        sample: sampleAt(lat: 39.50030, lon: 2.75000, speedMps: 6.5, secondsOffset: 5, accuracyM: 4.0),
        vehicles: vehicles,
      );
      engine.processSample(
        sample: sampleAt(lat: 39.50150, lon: 2.75000, speedMps: 8.5, secondsOffset: 20, accuracyM: 4.0),
        vehicles: vehicles,
      );

      // Última muestra precisa conduciendo (±4 m) seguida inmediatamente de rebote ±21 m quieto (< 25 m)
      const crispLat = 39.51000;
      const crispLon = 2.75500;
      engine.processSample(
        sample: sampleAt(lat: crispLat, lon: crispLon, speedMps: 3.8, secondsOffset: 60, accuracyM: 4.0),
        vehicles: vehicles,
      );
      engine.processSample(
        sample: sampleAt(lat: crispLat + 0.00012, lon: crispLon, speedMps: 0.0, secondsOffset: 64, accuracyM: 21.0),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.parkingCandidate);

      // Reanudación sostenida >= 8 s a 11 km/h sí vuelve a driving
      engine.processSample(
        sample: sampleAt(lat: crispLat + 0.00013, lon: crispLon, speedMps: 3.1, secondsOffset: 70, accuracyM: 8.0),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.parkingCandidate);
      engine.processSample(
        sample: sampleAt(lat: crispLat + 0.00018, lon: crispLon, speedMps: 3.1, secondsOffset: 79, accuracyM: 8.0),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.driving);

      // Si luego se para con ±21 m cerca de crispLat, preserva el ancla ±4 m
      engine.processSample(
        sample: sampleAt(lat: crispLat, lon: crispLon, speedMps: 4.0, secondsOffset: 90, accuracyM: 4.0),
        vehicles: vehicles,
      );
      engine.processSample(
        sample: sampleAt(lat: crispLat + 0.00010, lon: crispLon, speedMps: 0.0, secondsOffset: 94, accuracyM: 21.0),
        vehicles: vehicles,
      );
      final effect = engine.evaluateStationaryTimeout(t0.add(const Duration(seconds: 400)));
      expect(effect, isA<TrackerAmbiguousParkEffect>());
      final conf = (effect as TrackerAmbiguousParkEffect).confirmation;
      expect(conf.latitude, closeTo(crispLat, 1e-6));
      expect(conf.accuracyM, 4.0);
    });

    test('blocks coarse ±100 m and ±50 m spikes in nearVehicle from starting driving without IN_VEHICLE', () {
      final engine = ParkingDetectorEngine();
      final vehicles = [
        const VehicleSnapshot(
          id: 'car-1',
          name: 'Toyota Auris',
          colorHex: '#111827',
          lastLatitude: 39.51400,
          lastLongitude: 2.75200,
        ),
      ];

      // Entra en nearVehicle con fijación de ahorro de energía (±80 m, quieto)
      engine.processSample(
        sample: sampleAt(
          lat: 39.51430,
          lon: 2.75200,
          speedMps: 0.0,
          secondsOffset: 0,
          accuracyM: 80.0,
        ),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.nearVehicle);

      // Picos falsos de velocidad cerca de casa con ±100 m y ±50 m (act=unknown)
      engine.processSample(
        sample: sampleAt(
          lat: 39.51470,
          lon: 2.75200,
          speedMps: 8.0,
          secondsOffset: 10,
          accuracyM: 100.0,
        ),
        vehicles: vehicles,
      );
      engine.processSample(
        sample: sampleAt(
          lat: 39.51480,
          lon: 2.75200,
          speedMps: 6.5,
          secondsOffset: 25,
          accuracyM: 50.0,
        ),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.nearVehicle);

      // Con precisión GPS real (<= 35 m) sostenida sí entra en driving
      engine.processSample(
        sample: sampleAt(
          lat: 39.51460,
          lon: 2.75200,
          speedMps: 5.5,
          secondsOffset: 40,
          accuracyM: 8.0,
        ),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.nearVehicle);
      engine.processSample(
        sample: sampleAt(
          lat: 39.51550,
          lon: 2.75200,
          speedMps: 6.8,
          secondsOffset: 54,
          accuracyM: 6.0,
        ),
        vehicles: vehicles,
      );
      expect(engine.state, ParkingTrackerState.driving);
    });
  });

  group('GroupInvite QR parsing', () {
    test('extracts token from pincoche URI or valid raw token', () {
      final invite = GroupInvite(
        token: 'abcdef1234567890abcdef',
        groupId: 'g1',
        groupName: 'Familia',
        expiresAt: DateTime(2026, 12, 31),
      );
      expect(invite.toQrPayload(), startsWith('pincoche://invite?token='));
      expect(
        GroupInvite.parseTokenFromQr(invite.toQrPayload()),
        'abcdef1234567890abcdef',
      );
      expect(
        GroupInvite.parseTokenFromQr('abcdef1234567890abcdef'),
        'abcdef1234567890abcdef',
      );
      expect(GroupInvite.parseTokenFromQr('https://example.com'), isNull);
      expect(GroupInvite.parseTokenFromQr('short'), isNull);
    });
  });
}

