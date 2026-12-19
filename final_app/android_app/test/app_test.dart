import 'package:alaap_app/models.dart';
import 'package:alaap_app/services/sensor_coordinator.dart';
import 'package:alaap_app/services/wearable_data_source.dart';
import 'package:flutter_test/flutter_test.dart';

class _DeniedHealthSource extends HealthConnectDataSource {
  @override
  bool get available => false;

  @override
  bool get isSimulated => false;

  @override
  String get name => 'Fake Health Connect';

  @override
  Future<bool> requestPermissions() async => false;

  @override
  Future<WearableReading?> read({required String phase}) async =>
      const WearableReading(
        heartRate: 0,
        hrv: 0,
        restingHr: 0,
        sleepHours: 0,
        simulated: false,
        sourceName: 'Fake Health Connect',
        status: WearableStatus.permissionNeeded,
        message: 'Permission needed.',
      );
}

void main() {
  group('MockWatchDataSource', () {
    test('stressed baseline settles across pre, during, post', () async {
      final source = MockWatchDataSource(baselineMode: 'stressed');
      final pre = (await source.read(phase: 'pre'))!;
      final during = (await source.read(phase: 'during'))!;
      final post = (await source.read(phase: 'post'))!;

      expect(pre.simulated, isTrue);
      expect(pre.status, WearableStatus.simulated);
      expect(pre.heartRate, greaterThan(post.heartRate));
      expect(pre.hrv, lessThan(post.hrv));
      expect(pre.calmIndex, lessThan(during.calmIndex));
      expect(during.calmIndex, lessThan(post.calmIndex));
    });

    test('calm baseline starts settled and stays calm', () async {
      final source = MockWatchDataSource(baselineMode: 'calm');
      final pre = (await source.read(phase: 'pre'))!;
      final post = (await source.read(phase: 'post'))!;

      expect(pre.simulated, isTrue);
      expect(pre.calmIndex, greaterThan(0.6));
      expect(post.calmIndex, greaterThanOrEqualTo(pre.calmIndex - 0.05));
    });

    test('disconnected mode reports unavailable', () async {
      final source = MockWatchDataSource(baselineMode: 'disconnected');
      final reading = (await source.read(phase: 'pre'))!;
      expect(reading.status, WearableStatus.unavailable);
    });
  });

  group('SensorCoordinator', () {
    test('requires consent before reading the watch', () async {
      final coordinator = SensorCoordinator();
      coordinator.clearWatch();
      final reading = await coordinator.refreshWatch(phase: 'pre');
      expect(reading, isNull);
      expect(coordinator.watchReading, isNull);
    });

    test('falls back to simulated watch when Health Connect is denied', () async {
      final coordinator = SensorCoordinator()
        ..configure(
          face: false,
          motion: false,
          ambient: false,
          watch: true,
          mockWatch: false,
          watchMode: 'stressed',
        )
        ..setWatchSource(_DeniedHealthSource());

      final reading = await coordinator.refreshWatch(phase: 'pre');
      expect(reading, isA<WearableReading>());
      expect(reading!.simulated, isTrue);
      expect(reading.status, WearableStatus.simulated);
      expect(coordinator.watchReading!.simulated, isTrue);
      expect(watchStatus(coordinator.watchReading, consented: true), SensorStatus.simulated);
    });

    test('summary contains only aggregated numeric keys from consented sensors',
        () async {
      final coordinator = SensorCoordinator()
        ..configure(
          face: false,
          motion: false,
          ambient: false,
          watch: true,
          mockWatch: true,
          watchMode: 'stressed',
        );
      await coordinator.refreshWatch(phase: 'pre');
      final summary = coordinator.buildSummary();

      expect(summary['heart_rate'], isA<num>());
      expect(summary['hrv'], isA<num>());
      expect(summary['stress_index'], isA<num>());
      expect(summary.containsKey('frame'), isFalse);
      expect(summary.containsKey('audio'), isFalse);
    });

    test('unconsented sensors never contribute to the summary', () async {
      final coordinator = SensorCoordinator()
        ..configure(
          face: true,
          motion: true,
          ambient: true,
          watch: false,
          mockWatch: true,
          watchMode: 'calm',
        );
      await coordinator.refreshWatch(phase: 'pre');
      expect(coordinator.buildSummary(), isEmpty);
    });
  });

  group('Shift parsing', () {
    test('ShiftResult reads backend shift payload', () {
      final shift = ShiftResult.fromJson({
        'available': true,
        'before': {'kind': 'before', 'valence': -30, 'arousal': 40, 'emotion': 'Anxious'},
        'after': {'kind': 'after', 'valence': 10, 'arousal': 5, 'emotion': 'Calm'},
        'self_report': {
          'valence_delta': 40,
          'arousal_delta': -35,
          'valence_direction': 'more pleasant',
          'arousal_direction': 'calmer',
        },
        'sensor_trends': {
          'heart_rate': {'before': 84, 'after': 72, 'delta': -12},
        },
        'sensor_notes': ['Heart rate -12 bpm (calmer)'],
        'summary': 'Wellness estimate only.',
        'disclaimer': 'Non-clinical wellness estimate.',
      });

      expect(shift.available, isTrue);
      expect(shift.selfReport!.valenceDelta, 40);
      expect(shift.selfReport!.arousalDirection, 'calmer');
      expect(shift.sensorTrends['heart_rate']!.delta, -12);
      expect(shift.before!.mood.emotion, 'Anxious');
    });
  });
}
