import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// Aggregated motion wellness estimate from accelerometer + gyroscope.
class MotionReading {
  const MotionReading({
    required this.motionIndex,
    required this.restlessness,
    required this.calmIndex,
    required this.samples,
    required this.status,
    this.message = '',
  });

  /// 0..1 movement intensity (higher = more movement).
  final double motionIndex;

  /// 0..1 restlessness estimate (higher = more restless).
  final double restlessness;

  /// 0..1 calm estimate (higher = calmer).
  final double calmIndex;
  final int samples;
  final MotionStatus status;
  final String message;
}

enum MotionStatus { active, off, unavailable }

/// Listens to motion sensors at a low sampling rate and exposes smoothed
/// aggregate scores. Raw streams stay in memory and are never uploaded.
class MotionSensorService extends ChangeNotifier {
  StreamSubscription<UserAccelerometerEvent>? _accelSub;
  StreamSubscription<GyroscopeEvent>? _gyroSub;
  Timer? _decayTimer;

  bool _active = false;
  bool _unavailable = false;
  String _message = '';
  int _samples = 0;

  double _accelMagnitude = 0;
  double _gyroMagnitude = 0;
  double _motionIndex = 0;
  double _restlessness = 0;
  double _calmIndex = 1;

  bool get isActive => _active;
  bool get isUnavailable => _unavailable;
  String get message => _message;
  int get samples => _samples;

  MotionReading get reading => MotionReading(
    motionIndex: _motionIndex,
    restlessness: _restlessness,
    calmIndex: _calmIndex,
    samples: _samples,
    status: _active
        ? MotionStatus.active
        : (_unavailable ? MotionStatus.unavailable : MotionStatus.off),
    message: _message,
  );

  Map<String, dynamic> toSummary() => {
    'motion_index': double.parse(_motionIndex.toStringAsFixed(3)),
    'restlessness': double.parse(_restlessness.toStringAsFixed(3)),
    'calm_index': double.parse(_calmIndex.toStringAsFixed(3)),
  };

  Future<void> start() async {
    if (_active) return;
    _unavailable = false;
    _message = '';
    try {
      _accelSub = userAccelerometerEventStream(
        samplingPeriod: const Duration(milliseconds: 250),
      ).listen(_onAccel, onError: _onError);
      _gyroSub = gyroscopeEventStream(
        samplingPeriod: const Duration(milliseconds: 250),
      ).listen(_onGyro, onError: _onError);
      _active = true;
      _decayTimer = Timer.periodic(const Duration(seconds: 1), (_) => _recompute());
      notifyListeners();
    } catch (error) {
      _unavailable = true;
      _message = 'Motion sensors are not available on this device.';
      await stop();
    }
  }

  void _onAccel(UserAccelerometerEvent event) {
    _accelMagnitude = _magnitude(event.x, event.y, event.z);
    _samples++;
  }

  void _onGyro(GyroscopeEvent event) {
    _gyroMagnitude = _magnitude(event.x, event.y, event.z);
  }

  double _magnitude(double x, double y, double z) {
    final value = x * x + y * y + z * z;
    return value <= 0 ? 0 : _sqrt(value);
  }

  double _sqrt(double value) {
    // Newton's method keeps this dependency-free and accurate enough.
    if (value <= 0) return 0;
    var guess = value;
    for (var i = 0; i < 12; i++) {
      guess = 0.5 * (guess + value / guess);
    }
    return guess;
  }

  void _recompute() {
    if (!_active) return;
    // Normalize typical hand-held motion into 0..1.
    final accelScore = (_accelMagnitude / 6.0).clamp(0.0, 1.0).toDouble();
    final gyroScore = (_gyroMagnitude / 2.5).clamp(0.0, 1.0).toDouble();
    final targetMotion = ((accelScore * 0.6) + (gyroScore * 0.4)).clamp(0.0, 1.0).toDouble();
    _motionIndex = (_motionIndex * 0.7) + (targetMotion * 0.3);
    _restlessness = (_motionIndex * 0.85 + (gyroScore * 0.15)).clamp(0.0, 1.0).toDouble();
    _calmIndex = (1 - _restlessness).clamp(0.0, 1.0).toDouble();
    notifyListeners();
  }

  void _onError(Object error) {
    _unavailable = true;
    _message = 'Motion sensors are unavailable.';
    unawaited(stop());
  }

  Future<void> stop() async {
    _active = false;
    _decayTimer?.cancel();
    _decayTimer = null;
    await _accelSub?.cancel();
    await _gyroSub?.cancel();
    _accelSub = null;
    _gyroSub = null;
    _accelMagnitude = 0;
    _gyroMagnitude = 0;
    notifyListeners();
  }

  @override
  void dispose() {
    _active = false;
    _decayTimer?.cancel();
    unawaited(_accelSub?.cancel());
    unawaited(_gyroSub?.cancel());
    super.dispose();
  }
}
