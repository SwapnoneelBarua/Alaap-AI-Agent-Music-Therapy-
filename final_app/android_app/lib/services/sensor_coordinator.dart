import 'package:flutter/foundation.dart';

import '../models.dart';
import 'face_sensor_service.dart';
import 'motion_sensor_service.dart';
import 'wearable_data_source.dart';

/// Central coordinator for all opt-in wellness sensors.
///
/// Responsibilities:
/// - Enforce per-sensor consent (never starts a sensor without it).
/// - Keep raw streams on-device and expose only aggregated numeric summaries.
/// - Select the wearable source: Health Connect when available and permitted,
///   otherwise [MockWatchDataSource] with a clear "Simulated" badge.
/// - Support debug watch modes on emulators: stressed / calm / disconnected.
class SensorCoordinator extends ChangeNotifier {
  SensorCoordinator();

  final Map<String, dynamic> _lastSummaries = {};

  bool faceConsent = false;
  bool motionConsent = false;
  bool ambientLightConsent = false;
  bool watchConsent = false;
  bool useMockWatch = true;
  String debugWatchMode = 'stressed';

  WearableDataSource _watchSource = MockWatchDataSource();

  WearableReading? _watchReading;
  MotionReading _motionReading = const MotionReading(
    motionIndex: 0,
    restlessness: 0,
    calmIndex: 1,
    samples: 0,
    status: MotionStatus.off,
  );
  FaceReading _faceReading = FaceReading.off;
  double? _ambientLight;
  bool _ambientAvailable = true;

  WearableReading? get watchReading => _watchReading;
  MotionReading get motionReading => _motionReading;
  FaceReading get faceReading => _faceReading;
  double? get ambientLight => _ambientLight;
  bool get ambientAvailable => _ambientAvailable;
  bool get watchSimulated => _watchReading?.simulated ?? _watchSource.isSimulated;
  String get watchSourceName => _watchSource.name;

  void configure({
    required bool face,
    required bool motion,
    required bool ambient,
    required bool watch,
    required bool mockWatch,
    required String watchMode,
  }) {
    faceConsent = face;
    motionConsent = motion;
    ambientLightConsent = ambient;
    watchConsent = watch;
    useMockWatch = mockWatch;
    debugWatchMode = watchMode;
    if (_watchSource is MockWatchDataSource) {
      (_watchSource as MockWatchDataSource).baselineMode = watchMode;
    }
  }

  /// Reads the wearable source for the given session phase (`pre`, `during`, `post`).
  Future<WearableReading?> refreshWatch({required String phase}) async {
    if (!watchConsent) {
      _watchReading = null;
      notifyListeners();
      return null;
    }
    final source = _watchSource;
    WearableReading? reading;
    try {
      reading = await source.read(phase: phase);
    } catch (_) {
      reading = null;
    }
    // Graceful fallback: any missing Health Connect, missing permission, or
    // empty wearable data switches to the clearly labeled simulated source.
    if (reading == null ||
        reading.status == WearableStatus.unavailable ||
        reading.status == WearableStatus.permissionNeeded ||
        reading.status == WearableStatus.off) {
      if (source is! MockWatchDataSource) {
        _watchSource = MockWatchDataSource(baselineMode: debugWatchMode);
        reading = await _watchSource.read(phase: phase);
      }
    }
    _watchReading = reading;
    if (reading != null && reading.status != WearableStatus.unavailable) {
      _lastSummaries['watch'] = reading.toSummary();
    }
    notifyListeners();
    return reading;
  }

  /// Injects real Health Connect readings when the platform plugin provides them.
  void setWatchSource(WearableDataSource source) {
    _watchSource = source;
    notifyListeners();
  }

  void setMotionReading(MotionReading reading) {
    _motionReading = reading;
    if (reading.status == MotionStatus.active) {
      _lastSummaries['motion'] = {
        'motion_index': double.parse(reading.motionIndex.toStringAsFixed(3)),
        'restlessness': double.parse(reading.restlessness.toStringAsFixed(3)),
        'calm_index': double.parse(reading.calmIndex.toStringAsFixed(3)),
      };
    }
    notifyListeners();
  }

  void setFaceReading(FaceReading reading) {
    _faceReading = reading;
    if (reading.status == FaceStatus.active && reading.facesDetected > 0) {
      _lastSummaries['face'] = {
        'smile_probability': double.parse(reading.smileProbability.toStringAsFixed(3)),
        'eye_openness': double.parse(reading.eyeOpenness.toStringAsFixed(3)),
        'head_stability': double.parse(reading.headStability.toStringAsFixed(3)),
      };
    }
    notifyListeners();
  }

  void setAmbientLight(double? lux) {
    _ambientLight = lux;
    if (lux != null) {
      _lastSummaries['ambient_light'] = {'ambient_light_lux': double.parse(lux.toStringAsFixed(1))};
    }
    notifyListeners();
  }

  void markAmbientUnavailable() {
    _ambientAvailable = false;
    notifyListeners();
  }

  void markAmbientAvailable() {
    _ambientAvailable = true;
    notifyListeners();
  }

  void resetSessionReadings() {
    _lastSummaries.clear();
    _motionReading = const MotionReading(
      motionIndex: 0,
      restlessness: 0,
      calmIndex: 1,
      samples: 0,
      status: MotionStatus.off,
    );
    _faceReading = FaceReading.off;
  }

  /// Aggregated numeric summary safe to send to the local backend.
  /// Contains only numbers/booleans from consented sensors; never raw streams.
  Map<String, dynamic> buildSummary() {
    final summary = <String, dynamic>{};
    if (motionConsent && _motionReading.status == MotionStatus.active) {
      summary.addAll(_lastSummaries['motion'] as Map<String, dynamic>? ?? const {});
    }
    if (faceConsent && _faceReading.status == FaceStatus.active && _faceReading.facesDetected > 0) {
      summary.addAll(_lastSummaries['face'] as Map<String, dynamic>? ?? const {});
    }
    if (ambientLightConsent && _ambientLight != null) {
      summary.addAll(_lastSummaries['ambient_light'] as Map<String, dynamic>? ?? const {});
    }
    if (watchConsent && _watchReading != null && _watchReading!.status != WearableStatus.unavailable) {
      summary.addAll(_watchReading!.toSummary());
    }
    return summary;
  }

  /// Summary for a check-in snapshot (only sensors with consent and data).
  Map<String, dynamic> snapshotForCheckin() => buildSummary();

  void clearWatch() {
    _watchReading = null;
    notifyListeners();
  }

  // Exposed for tests and UI previews.
  void debugSetWatchReading(WearableReading reading) {
    _watchReading = reading;
    notifyListeners();
  }
}

/// Helpful label describing whether any sensor can contribute data.
String sensorStatusLabel(SensorStatus status) => switch (status) {
  SensorStatus.active => 'Active',
  SensorStatus.simulated => 'Simulated',
  SensorStatus.permissionNeeded => 'Permission needed',
  SensorStatus.off => 'Off',
  SensorStatus.unavailable => 'Unavailable',
};

enum SensorStatus { active, simulated, permissionNeeded, off, unavailable }

/// Convenience mapper from domain statuses to UI labels.
SensorStatus faceStatus(FaceReading reading) => switch (reading.status) {
  FaceStatus.active => SensorStatus.active,
  FaceStatus.permissionNeeded => SensorStatus.permissionNeeded,
  FaceStatus.unavailable => SensorStatus.unavailable,
  FaceStatus.off => SensorStatus.off,
};

SensorStatus motionStatus(MotionReading reading) => switch (reading.status) {
  MotionStatus.active => SensorStatus.active,
  MotionStatus.unavailable => SensorStatus.unavailable,
  MotionStatus.off => SensorStatus.off,
};

SensorStatus watchStatus(WearableReading? reading, {required bool consented}) {
  if (!consented) return SensorStatus.off;
  if (reading == null) return SensorStatus.off;
  return switch (reading.status) {
    WearableStatus.active => SensorStatus.active,
    WearableStatus.simulated => SensorStatus.simulated,
    WearableStatus.permissionNeeded => SensorStatus.permissionNeeded,
    WearableStatus.unavailable => SensorStatus.unavailable,
    WearableStatus.off => SensorStatus.off,
  };
}

/// Small helper used by the UI to describe a check-in mood.
String moodWord(MoodPoint? mood) => mood?.emotion ?? 'unsure';
