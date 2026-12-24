import '../../core/utils/geo_utils.dart';
import '../models/parking_detection.dart';

/// Configuración de umbrales del algoritmo automático de aparcamiento.
class ParkingDetectorConfig {
  const ParkingDetectorConfig({
    this.maxIdleAccuracyM = 150.0,
    this.maxGarageWakeAccuracyM = 250.0,
    this.maxPrecisionAccuracyM = 60.0,
    this.maxDrivingStartAccuracyM = 35.0,
    this.nearVehicleRadiusM = 110.0,
    this.garageWakeRadiusM = 350.0,
    this.leaveNearRadiusM = 190.0,
    this.drivingStartSpeedMps = 4.2, // ~15.1 km/h
    this.urbanDrivingMinSpeedMps = 3.3, // ~11.9 km/h (trayectos urbanos)
    this.trafficResumeSpeedMps = 2.6, // ~9.4 km/h (atasco 10-20 km/h)
    this.resumeFromCandidateClearSpeedMps = 5.5, // ~20 km/h (reanudación clara)
    this.resumeFromCandidateConfirmDuration = const Duration(seconds: 8),
    this.resumeFromCandidateDistanceM = 35.0,
    this.resumeFromCandidateMaxAccuracyM = 25.0,
    this.walkingMaxSpeedMps = 1.55, // ~5.6 km/h (marcha humana o quieto)
    this.drivingConfirmDuration = const Duration(seconds: 12),
    this.urbanDrivingWindow = const Duration(seconds: 30),
    this.walkAwayDistanceM = 50.0,
    this.fastWalkConfirmDuration = const Duration(seconds: 60),
    this.walkingNearbyConfirmDuration = const Duration(seconds: 100),
    this.stationaryConfirmDuration = const Duration(minutes: 5),
    this.drivingSignalLossTimeout = const Duration(minutes: 3),
    this.drivingSignalLossWithMotionTimeout = const Duration(seconds: 75),
    this.resumeWindowDuration = const Duration(minutes: 15),
    this.resumeDrivingConfirmDuration = const Duration(seconds: 20),
    this.bluetoothDisconnectConfirmDuration = const Duration(seconds: 15),
    this.maxAnchorUpdateDriftM = 12.0,
    this.preferredAnchorAccuracyM = 15.0,
    this.requireConfirmationForSingleVehicle = true,
  });

  final double maxIdleAccuracyM;
  final double maxGarageWakeAccuracyM;
  final double maxPrecisionAccuracyM;
  final double maxDrivingStartAccuracyM;
  final double nearVehicleRadiusM;
  final double garageWakeRadiusM;
  final double leaveNearRadiusM;
  final double drivingStartSpeedMps;
  final double urbanDrivingMinSpeedMps;
  final double trafficResumeSpeedMps;
  final double resumeFromCandidateClearSpeedMps;
  final Duration resumeFromCandidateConfirmDuration;
  final double resumeFromCandidateDistanceM;
  final double resumeFromCandidateMaxAccuracyM;
  final double walkingMaxSpeedMps;
  final Duration drivingConfirmDuration;
  final Duration urbanDrivingWindow;
  final double walkAwayDistanceM;
  final Duration fastWalkConfirmDuration;
  final Duration walkingNearbyConfirmDuration;
  final Duration stationaryConfirmDuration;
  final Duration drivingSignalLossTimeout;
  final Duration drivingSignalLossWithMotionTimeout;
  final Duration resumeWindowDuration;
  final Duration resumeDrivingConfirmDuration;
  final Duration bluetoothDisconnectConfirmDuration;
  final double maxAnchorUpdateDriftM;
  final double preferredAnchorAccuracyM;
  final bool requireConfirmationForSingleVehicle;
}

/// Máquina de estados determinista que detecta el ciclo completo:
/// `idleAway` -> `nearVehicle` -> `driving` -> `parkingCandidate` -> aparcado
/// (con tolerancia a semáforos, atascos, relevo de conductor, garajes y Bluetooth).
class ParkingDetectorEngine {
  ParkingDetectorEngine({this.config = const ParkingDetectorConfig()});

  final ParkingDetectorConfig config;

  ParkingTrackerState _state = ParkingTrackerState.idleAway;
  List<VehicleSnapshot> _candidateVehicles = const [];
  LocationSample? _lastSample;
  LocationSample? _nearAnchor;
  LocationSample? _initialStopAnchor;
  LocationSample? _candidateAnchor;
  LocationSample? _lastDrivingSample;
  DateTime? _drivingWindowStart;
  DateTime? _lastFastNearSampleAt;
  int _accumulatedDrivingSeconds = 0;
  DateTime? _parkingCandidateSince;
  DateTime? _tripStartedAt;
  DateTime? _recentPromptedAt;
  List<VehicleSnapshot> _recentPromptCandidates = const [];
  DateTime? _resumeDrivingSince;
  DateTime? _resumeCandidateSince;
  bool _hasObservedReportedSpeed = false;

  // Bluetooth autorizado (anula falsos positivos GPS para ese vehículo)
  String? _activeBluetoothVehicleId;
  DateTime? _btDisconnectedSince;

  // Historial breve en memoria (solo últimos 3 min en RAM) para relevo de conductor
  final List<LocationSample> _recentTrail = [];

  ParkingTrackerState get state => _state;
  List<VehicleSnapshot> get candidateVehicles =>
      List.unmodifiable(_candidateVehicles);
  DateTime? get recentPromptedAt => _recentPromptedAt;
  bool get hasActiveBluetoothTrip => _activeBluetoothVehicleId != null;

  /// Procesa una muestra GPS entrante junto con la pista opcional de actividad física.
  TrackerEffect processSample({
    required LocationSample sample,
    required List<VehicleSnapshot> vehicles,
    MotionHint motionHint = MotionHint.unknown,
    bool bluetoothMonitoringActive = false,
  }) {
    final prevSample = _lastSample;
    final effectiveSpeed = _computeEffectiveSpeed(sample, prevSample);

    if (!_isSampleUsable(
      sample: sample,
      effectiveSpeed: effectiveSpeed,
      motionHint: motionHint,
    )) {
      return const TrackerNoEffect();
    }

    _lastSample = sample;
    _recordTrailSample(sample);

    // Si hay un trayecto Bluetooth activo, seguimos actualizando la última
    // coordenada válida en movimiento (incluso justo al entrar en garaje).
    if (_activeBluetoothVehicleId != null) {
      if (sample.accuracyM <= config.maxPrecisionAccuracyM) {
        _lastDrivingSample = sample;
      }
      return const TrackerNoEffect();
    }

    final gpsEligibleVehicles = bluetoothMonitoringActive
        ? vehicles.where((v) => (v.bluetoothAddress ?? '').isEmpty).toList()
        : vehicles;

    switch (_state) {
      case ParkingTrackerState.idleAway:
        final resumeEffect = _checkResumeTripWindow(
          sample: sample,
          effectiveSpeed: effectiveSpeed,
        );
        if (resumeEffect != null) {
          return resumeEffect;
        }
        if (_resumeDrivingSince != null) {
          return const TrackerNoEffect();
        }

        final nearby = _findVehiclesNear(
          sample.latitude,
          sample.longitude,
          gpsEligibleVehicles,
          radiusM: config.nearVehicleRadiusM,
        );
        if (nearby.isNotEmpty &&
            sample.accuracyM <= config.maxIdleAccuracyM) {
          _enterNearVehicle(
            sample: sample,
            candidates: _expandCoParkedCluster(nearby, gpsEligibleVehicles),
            effectiveSpeed: effectiveSpeed,
            motionHint: motionHint,
          );
          return const TrackerNoEffect();
        }

        // Despertar al salir de garaje si ya circula en vehículo en un radio amplio
        if (motionHint == MotionHint.inVehicle &&
            effectiveSpeed >= config.drivingStartSpeedMps) {
          final wakeNearby = _findVehiclesNear(
            sample.latitude,
            sample.longitude,
            gpsEligibleVehicles,
            radiusM: config.garageWakeRadiusM,
          );
          if (wakeNearby.isNotEmpty) {
            _enterNearVehicle(
              sample: sample,
              candidates: _expandCoParkedCluster(
                wakeNearby,
                gpsEligibleVehicles,
              ),
              effectiveSpeed: effectiveSpeed,
              motionHint: motionHint,
            );
          }
        }
        return const TrackerNoEffect();

      case ParkingTrackerState.nearVehicle:
        final accurateToStartDriving =
            sample.accuracyM <= config.maxDrivingStartAccuracyM;
        final isDrivingSpeed =
            accurateToStartDriving &&
            (effectiveSpeed >= config.urbanDrivingMinSpeedMps ||
                (motionHint == MotionHint.inVehicle &&
                    effectiveSpeed >= config.trafficResumeSpeedMps));

        if (isDrivingSpeed) {
          _drivingWindowStart ??= sample.timestamp;
          if (_lastFastNearSampleAt != null) {
            final gap = sample.timestamp.difference(_lastFastNearSampleAt!);
            if (gap <= config.urbanDrivingWindow && !gap.isNegative) {
              _accumulatedDrivingSeconds += gap.inSeconds;
            } else {
              _accumulatedDrivingSeconds = 0;
              _drivingWindowStart = sample.timestamp;
            }
          }
          _lastFastNearSampleAt = sample.timestamp;

          final traveledEnough = _hasTraveledUrbanTripDistance(sample);
          if (_accumulatedDrivingSeconds >=
                  config.drivingConfirmDuration.inSeconds ||
              traveledEnough) {
            _enterDriving(sample: sample);
          }
          return const TrackerNoEffect();
        }

        // Pausa breve (semáforo/ceda): conservamos el acumulado si sigue dentro de la ventana
        final windowStart = _lastFastNearSampleAt ?? _drivingWindowStart;
        if (windowStart != null &&
            sample.timestamp.difference(windowStart) > config.urbanDrivingWindow) {
          _accumulatedDrivingSeconds = 0;
          _drivingWindowStart = null;
          _lastFastNearSampleAt = null;
        }

        // Comprobar si se alejó a pie del coche sin haber conducido
        if (sample.accuracyM <= config.maxPrecisionAccuracyM &&
            effectiveSpeed <= config.walkingMaxSpeedMps) {
          final stillNear = _isNearAnyCandidate(
            sample.latitude,
            sample.longitude,
            _candidateVehicles,
            radiusM: config.leaveNearRadiusM,
          );
          if (!stillNear) {
            _resetToIdle();
          }
        }
        return const TrackerNoEffect();

      case ParkingTrackerState.driving:
        if (effectiveSpeed <= config.walkingMaxSpeedMps) {
          _enterParkingCandidate(sample);
        } else if (sample.accuracyM <= config.maxPrecisionAccuracyM) {
          _lastDrivingSample = sample;
        }
        return const TrackerNoEffect();

      case ParkingTrackerState.parkingCandidate:
        final resumingSpeed =
            effectiveSpeed >= config.trafficResumeSpeedMps ||
            (motionHint == MotionHint.inVehicle &&
                effectiveSpeed >= config.drivingStartSpeedMps);

        if (resumingSpeed) {
          final isAccurate =
              sample.accuracyM <= config.resumeFromCandidateMaxAccuracyM;
          final clearHighSpeed =
              isAccurate &&
              effectiveSpeed >= config.resumeFromCandidateClearSpeedMps;
          final anchorForDist = _initialStopAnchor;
          final movedFarFromStop =
              isAccurate &&
              anchorForDist != null &&
              GeoUtils.distanceMeters(
                    anchorForDist.latitude,
                    anchorForDist.longitude,
                    sample.latitude,
                    sample.longitude,
                  ) >=
                  config.resumeFromCandidateDistanceM;

          _resumeCandidateSince ??= sample.timestamp;
          final sustained =
              sample.timestamp.difference(_resumeCandidateSince!) >=
              config.resumeFromCandidateConfirmDuration;

          if (clearHighSpeed || movedFarFromStop || sustained) {
            _state = ParkingTrackerState.driving;
            _lastDrivingSample =
                isAccurate ? sample : (_lastDrivingSample ?? sample);
            _parkingCandidateSince = null;
            _initialStopAnchor = null;
            _candidateAnchor = null;
            _resumeCandidateSince = null;
            return const TrackerNoEffect();
          }
        } else if (effectiveSpeed <= config.walkingMaxSpeedMps) {
          _resumeCandidateSince = null;
        }

        final initial = _initialStopAnchor;
        final currentAnchor = _candidateAnchor;
        if (initial != null &&
            currentAnchor != null &&
            sample.accuracyM <= config.maxPrecisionAccuracyM) {
          final driftFromInitial = GeoUtils.distanceMeters(
            initial.latitude,
            initial.longitude,
            sample.latitude,
            sample.longitude,
          );
          // Solo mejoramos la precisión si estamos a < 12 m del punto inicial
          // y la precisión GPS nueva es estrictamente mejor (nunca se sustituye
          // un ancla buena por un rebote impreciso).
          if (driftFromInitial < config.maxAnchorUpdateDriftM &&
              sample.accuracyM < currentAnchor.accuracyM) {
            _candidateAnchor = sample;
          }
        }

        return _evaluateCandidateConfirmation(
          now: sample.timestamp,
          currentSample: sample,
          motionHint: motionHint,
          effectiveSpeed: effectiveSpeed,
        );
    }
  }

  /// Intenta enganchar retroactivamente un viaje tras refrescar coches desde Supabase
  /// (útil si el otro conductor movió el coche hace < 15 min y tu caché estaba atrasada).
  bool tryAttachRetroactiveTrip({
    required List<VehicleSnapshot> vehicles,
    required MotionHint motionHint,
    required DateTime now,
    bool bluetoothMonitoringActive = false,
  }) {
    if (_state != ParkingTrackerState.idleAway || _recentTrail.isEmpty) {
      return false;
    }

    final latest = _recentTrail.last;
    if (now.difference(latest.timestamp) > const Duration(minutes: 3)) {
      return false;
    }
    final prev =
        _recentTrail.length >= 2 ? _recentTrail[_recentTrail.length - 2] : null;
    final currentSpeed = _computeEffectiveSpeed(latest, prev);
    final clearlyMoving =
        motionHint == MotionHint.inVehicle ||
        currentSpeed >= config.urbanDrivingMinSpeedMps;
    if (!clearlyMoving) {
      return false;
    }

    final eligible = bluetoothMonitoringActive
        ? vehicles.where((v) => (v.bluetoothAddress ?? '').isEmpty).toList()
        : vehicles;
    if (eligible.isEmpty) return false;

    for (final sample in _recentTrail) {
      final near = _findVehiclesNear(
        sample.latitude,
        sample.longitude,
        eligible,
        radiusM: config.nearVehicleRadiusM,
      );
      if (near.isNotEmpty) {
        _candidateVehicles = _expandCoParkedCluster(near, eligible);
        _state = ParkingTrackerState.driving;
        _tripStartedAt = sample.timestamp;
        _lastDrivingSample = latest;
        _parkingCandidateSince = null;
        _initialStopAnchor = null;
        _candidateAnchor = null;
        clearResumeWindow();
        return true;
      }
    }
    return false;
  }

  /// Sincroniza el detector con el estado Bluetooth nativo del vehículo vinculado.
  TrackerEffect processBluetoothState({
    required BluetoothRuntimeState btState,
    required List<VehicleSnapshot> vehicles,
    required DateTime now,
    LocationSample? fallbackLocation,
  }) {
    final connectedSet =
        btState.connectedAddresses.map((e) => e.trim().toLowerCase()).toSet();

    VehicleSnapshot? connectedVehicle;
    for (final v in vehicles) {
      final addr = v.bluetoothAddress?.trim().toLowerCase();
      if (addr != null && addr.isNotEmpty && connectedSet.contains(addr)) {
        connectedVehicle = v;
        break;
      }
    }

    if (connectedVehicle != null) {
      _activeBluetoothVehicleId = connectedVehicle.id;
      _btDisconnectedSince = null;
      _state = ParkingTrackerState.driving;
      _candidateVehicles = [connectedVehicle];
      _tripStartedAt ??= now;
      _lastDrivingSample ??= _lastSample ?? fallbackLocation;
      _parkingCandidateSince = null;
      _initialStopAnchor = null;
      _candidateAnchor = null;
      clearResumeWindow();
      return const TrackerNoEffect();
    }

    final activeId = _activeBluetoothVehicleId;
    if (activeId == null) {
      return const TrackerNoEffect();
    }

    final btVehicle =
        vehicles.where((v) => v.id == activeId).firstOrNull ??
        _candidateVehicles.where((v) => v.id == activeId).firstOrNull;
    if (btVehicle == null) {
      _activeBluetoothVehicleId = null;
      _btDisconnectedSince = null;
      _resetToIdle();
      return const TrackerNoEffect();
    }

    _btDisconnectedSince ??= btState.lastDisconnectedAt ?? now;
    if (now.difference(_btDisconnectedSince!) <
        config.bluetoothDisconnectConfirmDuration) {
      return const TrackerNoEffect();
    }

    final anchor = _lastDrivingSample ?? _lastSample ?? fallbackLocation;
    final btLabel = btVehicle.bluetoothName?.trim().isNotEmpty == true
        ? btVehicle.bluetoothName!.trim()
        : btVehicle.name;

    _activeBluetoothVehicleId = null;
    _btDisconnectedSince = null;

    if (anchor == null) {
      _resetToIdle();
      return const TrackerNoEffect();
    }

    _candidateVehicles = [btVehicle];
    _initialStopAnchor = anchor;
    _candidateAnchor = anchor;
    _parkingCandidateSince = anchor.timestamp;

    return _confirmParking(
      now: now,
      locationNote: 'Desconexión Bluetooth de $btLabel',
    );
  }

  /// Evaluado por el temporizador de vigilancia cuando deja de llegar GPS en garajes/edificios.
  TrackerEffect evaluateStationaryTimeout(
    DateTime now, {
    MotionHint motionHint = MotionHint.unknown,
  }) {
    if (_activeBluetoothVehicleId != null) {
      return const TrackerNoEffect();
    }

    // 1. Pérdida de señal GPS al entrar directamente en garaje estando en `driving`
    if (_state == ParkingTrackerState.driving && _lastDrivingSample != null) {
      final silentFor = now.difference(_lastDrivingSample!.timestamp);
      final threshold =
          (motionHint == MotionHint.walking || motionHint == MotionHint.still)
          ? config.drivingSignalLossWithMotionTimeout
          : config.drivingSignalLossTimeout;
      if (silentFor >= threshold) {
        _initialStopAnchor = _lastDrivingSample;
        _candidateAnchor = _lastDrivingSample;
        _parkingCandidateSince = _lastDrivingSample!.timestamp;
        return _confirmParking(
          now: now,
          locationNote: 'Última señal GPS antes de entrar en garaje/interior',
        );
      }
      return const TrackerNoEffect();
    }

    if (_state != ParkingTrackerState.parkingCandidate ||
        _parkingCandidateSince == null ||
        _candidateAnchor == null) {
      return const TrackerNoEffect();
    }

    final elapsed = now.difference(_parkingCandidateSince!);
    if (elapsed >= config.stationaryConfirmDuration) {
      return _confirmParking(now: now);
    }
    return const TrackerNoEffect();
  }

  /// Limpia la ventana de reanudación de viaje cuando el usuario ya respondió al aviso.
  void clearResumeWindow() {
    _recentPromptedAt = null;
    _recentPromptCandidates = const [];
    _resumeDrivingSince = null;
  }

  void reset() {
    _resetToIdle();
    clearResumeWindow();
    _lastSample = null;
    _hasObservedReportedSpeed = false;
    _activeBluetoothVehicleId = null;
    _btDisconnectedSince = null;
    _recentTrail.clear();
  }

  void _recordTrailSample(LocationSample sample) {
    _recentTrail.add(sample);
    final cutoff = sample.timestamp.subtract(const Duration(minutes: 3));
    _recentTrail.removeWhere((s) => s.timestamp.isBefore(cutoff));
    if (_recentTrail.length > 45) {
      _recentTrail.removeRange(0, _recentTrail.length - 45);
    }
  }

  void _enterNearVehicle({
    required LocationSample sample,
    required List<VehicleSnapshot> candidates,
    required double effectiveSpeed,
    required MotionHint motionHint,
  }) {
    _state = ParkingTrackerState.nearVehicle;
    _candidateVehicles = candidates;
    _nearAnchor = sample;
    final canOpenDrivingWindow =
        sample.accuracyM <= config.maxDrivingStartAccuracyM ||
        (motionHint == MotionHint.inVehicle &&
            effectiveSpeed >= config.drivingStartSpeedMps);
    final movingFast =
        canOpenDrivingWindow &&
        (effectiveSpeed >= config.urbanDrivingMinSpeedMps ||
            (motionHint == MotionHint.inVehicle &&
                effectiveSpeed >= config.trafficResumeSpeedMps));
    _drivingWindowStart = movingFast ? sample.timestamp : null;
    _lastFastNearSampleAt = movingFast ? sample.timestamp : null;
    _accumulatedDrivingSeconds = 0;
  }

  void _enterDriving({required LocationSample sample}) {
    _state = ParkingTrackerState.driving;
    _tripStartedAt = _drivingWindowStart ?? sample.timestamp;
    _lastDrivingSample = sample;
    _nearAnchor = null;
    _drivingWindowStart = null;
    _lastFastNearSampleAt = null;
    _accumulatedDrivingSeconds = 0;
    _parkingCandidateSince = null;
    _initialStopAnchor = null;
    _candidateAnchor = null;
    _resumeCandidateSince = null;
    clearResumeWindow();
  }

  void _enterParkingCandidate(LocationSample sample) {
    _state = ParkingTrackerState.parkingCandidate;
    _parkingCandidateSince = sample.timestamp;
    _resumeCandidateSince = null;
    final lastDrive = _lastDrivingSample;
    // Evitar sustituir una parada precisa (p. ej. ±4 m) por un rebote impreciso (±21 m)
    // al entrar en un edificio justo al detenernos.
    if (lastDrive != null &&
        sample.accuracyM > config.preferredAnchorAccuracyM &&
        lastDrive.accuracyM <= config.preferredAnchorAccuracyM &&
        GeoUtils.distanceMeters(
              lastDrive.latitude,
              lastDrive.longitude,
              sample.latitude,
              sample.longitude,
            ) <=
            25.0) {
      _initialStopAnchor = lastDrive;
      _candidateAnchor = lastDrive;
    } else {
      _initialStopAnchor = sample;
      _candidateAnchor = sample;
    }
  }

  bool _hasTraveledUrbanTripDistance(LocationSample sample) {
    final near = _nearAnchor;
    final winStart = _drivingWindowStart;
    if (near == null || winStart == null) return false;
    if (sample.accuracyM > config.maxPrecisionAccuracyM ||
        near.accuracyM > config.maxPrecisionAccuracyM) {
      return false;
    }
    final dist = GeoUtils.distanceMeters(
      near.latitude,
      near.longitude,
      sample.latitude,
      sample.longitude,
    );
    final elapsed = sample.timestamp.difference(winStart).inSeconds;
    if (elapsed < 6 || elapsed > 90 || dist < 150.0) {
      return false;
    }
    return (dist / elapsed) >= 2.8;
  }

  bool _isSampleUsable({
    required LocationSample sample,
    required double effectiveSpeed,
    required MotionHint motionHint,
  }) {
    if (_state == ParkingTrackerState.idleAway) {
      if (sample.accuracyM <= config.maxIdleAccuracyM) {
        return true;
      }
      return motionHint == MotionHint.inVehicle &&
          effectiveSpeed >= config.drivingStartSpeedMps &&
          sample.accuracyM <= config.maxGarageWakeAccuracyM;
    }

    if (sample.accuracyM <= config.maxPrecisionAccuracyM) {
      return true;
    }
    return _state == ParkingTrackerState.driving &&
        sample.accuracyM <= config.maxIdleAccuracyM &&
        (motionHint == MotionHint.inVehicle ||
            effectiveSpeed >= config.drivingStartSpeedMps);
  }

  TrackerEffect? _checkResumeTripWindow({
    required LocationSample sample,
    required double effectiveSpeed,
  }) {
    final promptedAt = _recentPromptedAt;
    if (promptedAt == null || _recentPromptCandidates.isEmpty) {
      return null;
    }

    if (sample.timestamp.difference(promptedAt) >
        config.resumeWindowDuration) {
      clearResumeWindow();
      return null;
    }

    if (effectiveSpeed >= config.drivingStartSpeedMps) {
      _resumeDrivingSince ??= sample.timestamp;
      if (sample.timestamp.difference(_resumeDrivingSince!) >=
          config.resumeDrivingConfirmDuration) {
        _candidateVehicles = List<VehicleSnapshot>.from(
          _recentPromptCandidates,
        );
        _state = ParkingTrackerState.driving;
        _lastDrivingSample = sample;
        _parkingCandidateSince = null;
        _initialStopAnchor = null;
        _candidateAnchor = null;
        clearResumeWindow();
        return const TrackerResumeTripEffect();
      }
    } else if (effectiveSpeed <= config.walkingMaxSpeedMps) {
      _resumeDrivingSince = null;
    }
    return null;
  }

  TrackerEffect _evaluateCandidateConfirmation({
    required DateTime now,
    required LocationSample currentSample,
    required MotionHint motionHint,
    required double effectiveSpeed,
  }) {
    final stoppedSince = _parkingCandidateSince;
    final anchor = _candidateAnchor;
    final initial = _initialStopAnchor ?? anchor;
    if (stoppedSince == null || anchor == null || initial == null) {
      return const TrackerNoEffect();
    }

    final stoppedElapsed = now.difference(stoppedSince);
    final walkedAwayM = currentSample.accuracyM <= config.maxPrecisionAccuracyM
        ? GeoUtils.distanceMeters(
            initial.latitude,
            initial.longitude,
            currentSample.latitude,
            currentSample.longitude,
          )
        : 0.0;

    if (walkedAwayM >= config.walkAwayDistanceM &&
        stoppedElapsed >= config.fastWalkConfirmDuration) {
      return _confirmParking(now: now);
    }

    if (motionHint == MotionHint.walking &&
        effectiveSpeed <= config.walkingMaxSpeedMps &&
        stoppedElapsed >= config.walkingNearbyConfirmDuration) {
      return _confirmParking(now: now);
    }

    if (stoppedElapsed >= config.stationaryConfirmDuration) {
      return _confirmParking(now: now);
    }

    return const TrackerNoEffect();
  }

  TrackerEffect _confirmParking({
    required DateTime now,
    String? locationNote,
  }) {
    final anchor = _candidateAnchor;
    final candidates = List<VehicleSnapshot>.from(_candidateVehicles);
    final tripStarted = _tripStartedAt;

    if (anchor == null || candidates.isEmpty) {
      _resetToIdle();
      return const TrackerNoEffect();
    }

    if (locationNote == null) {
      _recentPromptedAt = now;
      _recentPromptCandidates = candidates;
      _resumeDrivingSince = null;
    } else {
      clearResumeWindow();
    }
    _resetToIdle();

    if (candidates.length == 1 && !config.requireConfirmationForSingleVehicle) {
      final vehicle = candidates.first;
      clearResumeWindow();
      return TrackerAutoParkedEffect(
        vehicleId: vehicle.id,
        vehicleName: vehicle.name,
        latitude: anchor.latitude,
        longitude: anchor.longitude,
        accuracyM: anchor.accuracyM,
        parkedAt: anchor.timestamp,
      );
    }

    final confirmation = PendingParkingConfirmation(
      id: 'pending_${now.millisecondsSinceEpoch}',
      latitude: anchor.latitude,
      longitude: anchor.longitude,
      accuracyM: anchor.accuracyM,
      parkedAt: anchor.timestamp,
      candidateVehicles: candidates,
      locationNote: locationNote,
      tripStartedAt: tripStarted,
    );
    return TrackerAmbiguousParkEffect(confirmation);
  }

  double _computeEffectiveSpeed(
    LocationSample current,
    LocationSample? previous,
  ) {
    final reported = current.speedMps;
    if (reported != null && reported > 0.05 && reported < 80.0) {
      if (reported > 0.5) {
        _hasObservedReportedSpeed = true;
      }
      return reported;
    }

    if (_state == ParkingTrackerState.driving &&
        _hasObservedReportedSpeed &&
        reported != null &&
        reported <= config.walkingMaxSpeedMps) {
      return reported;
    }

    if (previous == null) return 0.0;
    final dt = current.timestamp.difference(previous.timestamp).inSeconds;
    if (dt < 3 || dt > 120) return 0.0;

    if (current.accuracyM > 35.0 || previous.accuracyM > 35.0) {
      return 0.0;
    }

    final dist = GeoUtils.distanceMeters(
      previous.latitude,
      previous.longitude,
      current.latitude,
      current.longitude,
    );

    final minMeaningful = (current.accuracyM + previous.accuracyM) * 0.75;
    if (dist <= minMeaningful) {
      return 0.0;
    }

    final computed = dist / dt;
    if (computed > 55.0) {
      return 0.0;
    }
    return computed;
  }

  List<VehicleSnapshot> _findVehiclesNear(
    double lat,
    double lon,
    List<VehicleSnapshot> vehicles, {
    required double radiusM,
  }) {
    final result = <VehicleSnapshot>[];
    for (final v in vehicles) {
      final vLat = v.lastLatitude;
      final vLon = v.lastLongitude;
      if (vLat == null || vLon == null) continue;
      if (GeoUtils.distanceMeters(lat, lon, vLat, vLon) <= radiusM) {
        result.add(v);
      }
    }
    return result;
  }

  List<VehicleSnapshot> _expandCoParkedCluster(
    List<VehicleSnapshot> seed,
    List<VehicleSnapshot> all,
  ) {
    final byId = <String, VehicleSnapshot>{for (final v in seed) v.id: v};
    for (final anchor in seed) {
      final aLat = anchor.lastLatitude;
      final aLon = anchor.lastLongitude;
      if (aLat == null || aLon == null) continue;
      for (final other in all) {
        if (byId.containsKey(other.id)) continue;
        final oLat = other.lastLatitude;
        final oLon = other.lastLongitude;
        if (oLat == null || oLon == null) continue;
        if (GeoUtils.distanceMeters(aLat, aLon, oLat, oLon) <=
            config.nearVehicleRadiusM) {
          byId[other.id] = other;
        }
      }
    }
    return byId.values.toList();
  }

  bool _isNearAnyCandidate(
    double lat,
    double lon,
    List<VehicleSnapshot> candidates, {
    required double radiusM,
  }) {
    for (final v in candidates) {
      final vLat = v.lastLatitude;
      final vLon = v.lastLongitude;
      if (vLat == null || vLon == null) continue;
      if (GeoUtils.distanceMeters(lat, lon, vLat, vLon) <= radiusM) {
        return true;
      }
    }
    return false;
  }

  void _resetToIdle() {
    _state = ParkingTrackerState.idleAway;
    _candidateVehicles = const [];
    _nearAnchor = null;
    _drivingWindowStart = null;
    _lastFastNearSampleAt = null;
    _accumulatedDrivingSeconds = 0;
    _parkingCandidateSince = null;
    _initialStopAnchor = null;
    _candidateAnchor = null;
    _lastDrivingSample = null;
    _tripStartedAt = null;
    _resumeCandidateSince = null;
  }

  Map<String, dynamic> toJson() => {
    'state': _state.name,
    'candidate_vehicles': _candidateVehicles.map((v) => v.toJson()).toList(),
    'last_sample': _lastSample?.toJson(),
    'near_anchor': _nearAnchor?.toJson(),
    'initial_stop_anchor': _initialStopAnchor?.toJson(),
    'candidate_anchor': _candidateAnchor?.toJson(),
    'last_driving_sample': _lastDrivingSample?.toJson(),
    'driving_window_start': _drivingWindowStart?.toIso8601String(),
    'last_fast_near_sample_at': _lastFastNearSampleAt?.toIso8601String(),
    'accumulated_driving_seconds': _accumulatedDrivingSeconds,
    'parking_candidate_since': _parkingCandidateSince?.toIso8601String(),
    'trip_started_at': _tripStartedAt?.toIso8601String(),
    'recent_prompted_at': _recentPromptedAt?.toIso8601String(),
    'recent_prompt_candidates':
        _recentPromptCandidates.map((v) => v.toJson()).toList(),
    'resume_driving_since': _resumeDrivingSince?.toIso8601String(),
    'resume_candidate_since': _resumeCandidateSince?.toIso8601String(),
    'has_observed_reported_speed': _hasObservedReportedSpeed,
    'active_bluetooth_vehicle_id': _activeBluetoothVehicleId,
    'bt_disconnected_since': _btDisconnectedSince?.toIso8601String(),
  };

  void restoreFromJson(Map<String, dynamic> json) {
    final stateName = json['state'] as String?;
    _state = ParkingTrackerState.values.firstWhere(
      (s) => s.name == stateName,
      orElse: () => ParkingTrackerState.idleAway,
    );

    final rawCandidates = json['candidate_vehicles'] as List<dynamic>? ?? const [];
    _candidateVehicles = rawCandidates
        .cast<Map<String, dynamic>>()
        .map(VehicleSnapshot.fromJson)
        .toList();

    LocationSample? parseSample(String key) {
      final raw = json[key] as Map<String, dynamic>?;
      return raw == null ? null : LocationSample.fromJson(raw);
    }

    DateTime? parseTime(String key) {
      final raw = json[key] as String?;
      return raw == null ? null : DateTime.parse(raw);
    }

    _lastSample = parseSample('last_sample');
    _nearAnchor = parseSample('near_anchor');
    _initialStopAnchor = parseSample('initial_stop_anchor');
    _candidateAnchor = parseSample('candidate_anchor');
    _lastDrivingSample = parseSample('last_driving_sample');

    _drivingWindowStart = parseTime('driving_window_start');
    _lastFastNearSampleAt = parseTime('last_fast_near_sample_at');
    _accumulatedDrivingSeconds =
        (json['accumulated_driving_seconds'] as num?)?.toInt() ?? 0;
    _parkingCandidateSince = parseTime('parking_candidate_since');
    _tripStartedAt = parseTime('trip_started_at');
    _recentPromptedAt = parseTime('recent_prompted_at');

    final rawRecentCands =
        json['recent_prompt_candidates'] as List<dynamic>? ?? const [];
    _recentPromptCandidates = rawRecentCands
        .cast<Map<String, dynamic>>()
        .map(VehicleSnapshot.fromJson)
        .toList();

    _resumeDrivingSince = parseTime('resume_driving_since');
    _resumeCandidateSince = parseTime('resume_candidate_since');
    _hasObservedReportedSpeed =
        (json['has_observed_reported_speed'] as bool?) ?? false;
    _activeBluetoothVehicleId = json['active_bluetooth_vehicle_id'] as String?;
    _btDisconnectedSince = parseTime('bt_disconnected_since');
  }
}
