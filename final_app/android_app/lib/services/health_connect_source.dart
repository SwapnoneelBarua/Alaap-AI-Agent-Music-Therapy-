import 'package:health/health.dart';
import 'package:flutter/foundation.dart';

import 'wearable_data_source.dart';

/// Real Android Health Connect reader for Wear OS / Samsung Health / Fitbit /
/// Garmin data. Reads only aggregated summary values (heart rate, HRV, resting
/// HR, sleep) and never stores or uploads raw samples.
///
/// Every failure mode is graceful: when Health Connect is missing, permissions
/// are not granted, or no data exists, [read] returns a reading with status
/// [WearableStatus.unavailable] / [WearableStatus.permissionNeeded] so the
/// coordinator can fall back to [MockWatchDataSource].
class HealthConnectWearableSource extends HealthConnectDataSource {
  HealthConnectWearableSource({Health? health}) : _health = health ?? Health();

  static const _types = <HealthDataType>[
    HealthDataType.HEART_RATE,
    HealthDataType.HEART_RATE_VARIABILITY_RMSSD,
    HealthDataType.RESTING_HEART_RATE,
    HealthDataType.SLEEP_ASLEEP,
  ];

  final Health _health;
  bool _configured = false;
  bool _available = false;
  bool _checked = false;

  @override
  String get name => 'Health Connect';

  @override
  bool get isSimulated => false;

  @override
  bool get available => _available;

  Future<void> _ensureConfigured() async {
    if (_configured) return;
    await _health.configure();
    _configured = true;
    _available = await _health.isHealthConnectAvailable();
    _checked = true;
  }

  /// Whether Health Connect exists on this device.
  Future<bool> checkAvailable() async {
    try {
      await _ensureConfigured();
      return _available;
    } catch (error) {
      debugPrint('Health Connect availability check failed: $error');
      _available = false;
      _checked = true;
      return false;
    }
  }

  @override
  Future<bool> requestPermissions() async {
    try {
      if (!await checkAvailable()) return false;
      final granted = await _health.hasPermissions(_types);
      if (granted == true) return true;
      return await _health.requestAuthorization(
        _types,
        permissions: List.filled(_types.length, HealthDataAccess.READ),
      );
    } catch (error) {
      debugPrint('Health Connect permission request failed: $error');
      return false;
    }
  }

  Future<_Snapshots> _readSnapshots() async {
    final now = DateTime.now();
    final dayAgo = now.subtract(const Duration(hours: 24));
    final recent = now.subtract(const Duration(minutes: 15));
    final points = await _health.getHealthDataFromTypes(
      types: _types,
      startTime: dayAgo,
      endTime: now,
    );

    double? latest(List<HealthDataPoint> list, HealthDataType type) {
      final matching = list.where((p) => p.type == type).toList()
        ..sort((a, b) => b.dateFrom.compareTo(a.dateFrom));
      if (matching.isEmpty) return null;
      final value = matching.first.value;
      if (value is NumericHealthValue) return value.numericValue.toDouble();
      return null;
    }

    double? averageRecent(List<HealthDataPoint> list, HealthDataType type) {
      final matching = list
          .where((p) => p.type == type && !p.dateFrom.isBefore(recent))
          .map((p) => p.value)
          .whereType<NumericHealthValue>()
          .map((v) => v.numericValue.toDouble())
          .where((v) => v > 0)
          .toList();
      if (matching.isEmpty) return null;
      return matching.reduce((a, b) => a + b) / matching.length;
    }

    final heartRate = averageRecent(points, HealthDataType.HEART_RATE);
    final hrv = averageRecent(points, HealthDataType.HEART_RATE_VARIABILITY_RMSSD);
    final restingHr = latest(points, HealthDataType.RESTING_HEART_RATE);

    // Sleep durations are reported in minutes; sum asleep intervals in the
    // last 24 hours and convert to hours.
    final sleepMinutes = points
        .where((p) => p.type == HealthDataType.SLEEP_ASLEEP)
        .map((p) => p.dateTo.difference(p.dateFrom).inMinutes)
        .fold<int>(0, (sum, minutes) => sum + (minutes > 0 ? minutes : 0));
    final sleepHours = sleepMinutes > 0 ? sleepMinutes / 60.0 : null;

    return _Snapshots(
      heartRate: heartRate,
      hrv: hrv,
      restingHr: restingHr,
      sleepHours: sleepHours,
    );
  }

  @override
  Future<WearableReading?> read({required String phase}) async {
    try {
      if (!await checkAvailable()) {
        return const WearableReading(
          heartRate: 0,
          hrv: 0,
          restingHr: 0,
          sleepHours: 0,
          simulated: false,
          sourceName: 'Health Connect',
          status: WearableStatus.unavailable,
          message: 'Health Connect is not installed on this device.',
        );
      }
      final granted = await _health.hasPermissions(_types);
      if (granted != true) {
        return const WearableReading(
          heartRate: 0,
          hrv: 0,
          restingHr: 0,
          sleepHours: 0,
          simulated: false,
          sourceName: 'Health Connect',
          status: WearableStatus.permissionNeeded,
          message: 'Health Connect permission is needed to read watch data.',
        );
      }
      final snapshots = await _readSnapshots();
      if (!snapshots.hasAny) {
        return const WearableReading(
          heartRate: 0,
          hrv: 0,
          restingHr: 0,
          sleepHours: 0,
          simulated: false,
          sourceName: 'Health Connect',
          status: WearableStatus.unavailable,
          message: 'No recent wearable readings found in Health Connect.',
        );
      }
      return WearableReading(
        heartRate: snapshots.heartRate ?? snapshots.restingHr ?? 0,
        hrv: snapshots.hrv ?? 0,
        restingHr: snapshots.restingHr ?? snapshots.heartRate ?? 0,
        sleepHours: snapshots.sleepHours ?? 0,
        simulated: false,
        sourceName: 'Health Connect',
        status: WearableStatus.active,
        message: 'Read from Health Connect.',
      );
    } catch (error) {
      debugPrint('Health Connect read failed: $error');
      return const WearableReading(
        heartRate: 0,
        hrv: 0,
        restingHr: 0,
        sleepHours: 0,
        simulated: false,
        sourceName: 'Health Connect',
        status: WearableStatus.unavailable,
        message: 'Could not read Health Connect data on this device.',
      );
    }
  }

  // Kept so the analyzer knows `_checked` is intentional telemetry state.
  bool get statusChecked => _checked;
}

class _Snapshots {
  const _Snapshots({this.heartRate, this.hrv, this.restingHr, this.sleepHours});

  final double? heartRate;
  final double? hrv;
  final double? restingHr;
  final double? sleepHours;

  bool get hasAny => heartRate != null || hrv != null || restingHr != null;
}
