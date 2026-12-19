import 'dart:async';

/// A single aggregated wellness reading from a wearable source.
///
/// Only summary numbers are ever held here; raw sensor streams never leave the
/// device. Every reading carries [simulated] so the UI can badge mock data.
class WearableReading {
  const WearableReading({
    required this.heartRate,
    required this.hrv,
    required this.restingHr,
    required this.sleepHours,
    required this.simulated,
    required this.sourceName,
    this.status = WearableStatus.active,
    this.message = '',
  });

  final double heartRate;
  final double hrv;
  final double restingHr;
  final double sleepHours;
  final bool simulated;
  final String sourceName;
  final WearableStatus status;
  final String message;

  /// Normalized 0..1 stress estimate (higher = more stress) for charts.
  double get stressIndex {
    final hrComponent = ((heartRate - 55) / 55).clamp(0.0, 1.0).toDouble();
    final hrvComponent = (1 - ((hrv - 20) / 70)).clamp(0.0, 1.0).toDouble();
    return ((hrComponent * 0.55) + (hrvComponent * 0.45)).clamp(0.0, 1.0).toDouble();
  }

  /// Normalized 0..1 calm estimate (higher = calmer) for charts.
  double get calmIndex => (1 - stressIndex).clamp(0.0, 1.0).toDouble();

  Map<String, dynamic> toSummary() => {
    'heart_rate': double.parse(heartRate.toStringAsFixed(1)),
    'hrv': double.parse(hrv.toStringAsFixed(1)),
    'resting_hr': double.parse(restingHr.toStringAsFixed(1)),
    'sleep_hours': double.parse(sleepHours.toStringAsFixed(1)),
    'stress_index': double.parse(stressIndex.toStringAsFixed(3)),
    'calm_index': double.parse(calmIndex.toStringAsFixed(3)),
    'watch_simulated': simulated,
  };
}

enum WearableStatus { active, simulated, permissionNeeded, unavailable, off }

/// Strategy interface for wearable/health data. Implementations must be cheap
/// to construct and safe to call on emulators with no health hardware.
abstract class WearableDataSource {
  String get name;
  bool get isSimulated;

  Future<WearableReading?> read({required String phase});
  Future<void> dispose() async {}
}

/// Simulated watch stream driven by session phase:
/// - pre-session baseline (stressed or calm depending on [baselineMode])
/// - gentle shift during music
/// - post-session recovery
///
/// Deterministic and lightly smoothed so charts look realistic on emulators.
class MockWatchDataSource implements WearableDataSource {
  MockWatchDataSource({this.baselineMode = 'stressed'});

  /// `stressed`, `calm`, or `disconnected`.
  String baselineMode;

  @override
  String get name => 'Simulated watch';

  @override
  bool get isSimulated => true;

  int _tick = 0;

  @override
  Future<WearableReading?> read({required String phase}) async {
    if (baselineMode == 'disconnected') {
      return const WearableReading(
        heartRate: 0,
        hrv: 0,
        restingHr: 0,
        sleepHours: 0,
        simulated: true,
        sourceName: 'Simulated watch',
        status: WearableStatus.unavailable,
        message: 'Simulated watch is disconnected.',
      );
    }
    _tick++;
    final stressed = baselineMode != 'calm';
    // phase progress: pre 0.0, during 0.5, post 1.0
    final progress = switch (phase) {
      'pre' => 0.0,
      'during' || 'session' => 0.5,
      'post' => 1.0,
      _ => 0.25,
    };
    final startHr = stressed ? 92.0 : 68.0;
    final endHr = stressed ? 72.0 : 64.0;
    final startHrv = stressed ? 28.0 : 62.0;
    final endHrv = stressed ? 52.0 : 68.0;
    final startStress = stressed ? 0.78 : 0.28;
    final endStress = stressed ? 0.32 : 0.22;

    final wave = _tick.isOdd ? 1.0 : -1.0;
    final jitter = (stressed ? 1.6 : 0.9) * wave;
    final hr = startHr + (endHr - startHr) * progress + jitter;
    final hrv = startHrv + (endHrv - startHrv) * progress - jitter * 0.9;
    final resting = stressed ? 74.0 - 6.0 * progress : 62.0 - 1.0 * progress;
    final sleep = stressed ? 5.4 + 0.4 * progress : 7.3 + 0.1 * progress;

    // Keep the stress index consistent with the phase for chart clarity.
    final targetStress = startStress + (endStress - startStress) * progress;
    final normalized = _readingWithStress(
      hr: hr,
      hrv: hrv,
      resting: resting,
      sleep: sleep,
      stress: targetStress + (stressed ? 0.02 * wave : 0.0),
    );
    return normalized;
  }

  WearableReading _readingWithStress({
    required double hr,
    required double hrv,
    required double resting,
    required double sleep,
    required double stress,
  }) {
    final clamped = stress.clamp(0.0, 1.0).toDouble();
    // Choose HRV/HR values consistent enough with the requested stress level.
    final adjustedHrv = (20 + (1 - clamped) * 60) + (hrv - (20 + (1 - clamped) * 60)) * 0.15;
    final adjustedHr = (58 + clamped * 40) + (hr - (58 + clamped * 40)) * 0.35;
    return WearableReading(
      heartRate: adjustedHr,
      hrv: adjustedHrv,
      restingHr: resting,
      sleepHours: sleep,
      simulated: true,
      sourceName: 'Simulated watch',
      status: WearableStatus.simulated,
      message: baselineMode == 'calm'
          ? 'Simulated calm baseline (debug).'
          : 'Simulated stressed baseline (debug).',
    );
  }

  @override
  Future<void> dispose() async {}
}

/// Marker interface for sources that depend on Android Health Connect.
///
/// The concrete implementation lives in `health_connect_source.dart`, which is
/// loaded conditionally so the app still builds and tests when the `health`
/// plugin is unavailable on the host platform.
abstract class HealthConnectDataSource extends WearableDataSource {
  bool get available;
  Future<bool> requestPermissions();
}
