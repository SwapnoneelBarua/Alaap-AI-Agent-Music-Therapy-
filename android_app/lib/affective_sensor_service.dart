import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:sensors_plus/sensors_plus.dart';

class AffectiveSensorService extends ChangeNotifier {
  final FaceDetector _faceDetector = FaceDetector(
    options: FaceDetectorOptions(
      enableClassification: true,
      performanceMode: FaceDetectorMode.fast,
    ),
  );
  final List<_AffectSample> _samples = [];
  final List<Map<String, dynamic>> _snapshots = [];
  final Stopwatch _clock = Stopwatch();
  StreamSubscription<UserAccelerometerEvent>? _accelerometerSubscription;
  StreamSubscription<GyroscopeEvent>? _gyroscopeSubscription;
  CameraController? _camera;
  Timer? _windowTimer;
  DateTime? _lastFaceAnalysis;
  DateTime? _lastWindow;
  double _acceleration = 0;
  double _rotation = 0;
  double? _facialValence;
  double? _facialTension;
  double? _engagement;
  Map<String, double>? _baseline;
  Map<String, double>? _current;
  bool _active = false;
  bool _isAnalyzing = false;
  String? _error;

  bool get isActive => _active && _camera?.value.isStreamingImages == true;
  String? get error => _error;
  bool get baselineReady => _baseline != null;

  Map<String, dynamic>? get telemetry {
    final current = _current;
    if (!isActive || current == null) return null;
    final baseline = _baseline;
    final deltas = baseline == null
        ? null
        : {
            'valence_shift': _signed(
              current['valence']! - baseline['valence']!,
            ),
            'arousal_shift': _signed(
              current['arousal']! - baseline['arousal']!,
            ),
            'tension_shift': _signed(
              current['tension']! - baseline['tension']!,
            ),
          };
    return {
      'sensing_active': true,
      'baseline': baseline,
      'current': current,
      'deltas': deltas,
      'trend_summary': baseline == null
          ? 'Baseline calibration in progress.'
          : _trendSummary(baseline, current),
      'snapshots': List<Map<String, dynamic>>.unmodifiable(_snapshots),
    };
  }

  Future<void> start() async {
    if (_active) return;
    _error = null;
    try {
      final cameras = await availableCameras();
      final frontCamera = cameras
          .where((camera) => camera.lensDirection == CameraLensDirection.front)
          .firstOrNull;
      if (frontCamera == null) {
        throw StateError('No front camera is available.');
      }

      final camera = CameraController(
        frontCamera,
        ResolutionPreset.low,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.nv21,
      );
      _camera = camera;
      await camera.initialize();
      _active = true;
      _clock.start();
      _lastWindow = DateTime.now();
      _accelerometerSubscription = userAccelerometerEventStream(
        samplingPeriod: const Duration(seconds: 1),
      ).listen(_onAccelerometer, onError: _onSensorError);
      _gyroscopeSubscription = gyroscopeEventStream(
        samplingPeriod: const Duration(seconds: 1),
      ).listen(_onGyroscope, onError: _onSensorError);
      await camera.startImageStream(_onCameraImage);
      _windowTimer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => _updateWindow(),
      );
      notifyListeners();
    } catch (error) {
      _error = _permissionMessage(error);
      await stop();
      notifyListeners();
      rethrow;
    }
  }

  void resetSession() {
    if (_active) return;
    _samples.clear();
    _snapshots.clear();
    _clock
      ..stop()
      ..reset();
    _lastFaceAnalysis = null;
    _lastWindow = null;
    _acceleration = 0;
    _rotation = 0;
    _facialValence = null;
    _facialTension = null;
    _engagement = null;
    _baseline = null;
    _current = null;
    _error = null;
    notifyListeners();
  }

  Future<void> stop() async {
    _active = false;
    _windowTimer?.cancel();
    _windowTimer = null;
    await _accelerometerSubscription?.cancel();
    await _gyroscopeSubscription?.cancel();
    _accelerometerSubscription = null;
    _gyroscopeSubscription = null;
    final camera = _camera;
    _camera = null;
    if (camera != null) {
      await _disposeCamera(camera);
    }
    _clock.stop();
    notifyListeners();
  }

  void _onAccelerometer(UserAccelerometerEvent event) {
    _acceleration = math.sqrt(
      event.x * event.x + event.y * event.y + event.z * event.z,
    );
    _recordMotion();
  }

  void _onGyroscope(GyroscopeEvent event) {
    _rotation = math.sqrt(
      event.x * event.x + event.y * event.y + event.z * event.z,
    );
    _recordMotion();
  }

  void _recordMotion() {
    if (!_active) return;
    final score = _clamp((_acceleration / 12 + _rotation / 2) / 2);
    _samples.add(_AffectSample(_clock.elapsed, motionArousal: score));
    _trimSamples();
  }

  void _onCameraImage(CameraImage image) {
    final now = DateTime.now();
    if (!_active ||
        _isAnalyzing ||
        _lastFaceAnalysis != null &&
            now.difference(_lastFaceAnalysis!) < const Duration(seconds: 1)) {
      return;
    }
    _lastFaceAnalysis = now;
    _isAnalyzing = true;
    unawaited(_analyzeFrame(image));
  }

  Future<void> _analyzeFrame(CameraImage image) async {
    final camera = _camera;
    if (!_active || camera == null || image.planes.length != 1) {
      _isAnalyzing = false;
      return;
    }
    final format = InputImageFormatValue.fromRawValue(image.format.raw);
    final rotation = InputImageRotationValue.fromRawValue(
      camera.description.sensorOrientation,
    );
    if (format != InputImageFormat.nv21 || rotation == null) {
      _isAnalyzing = false;
      return;
    }
    final input = InputImage.fromBytes(
      bytes: image.planes.first.bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format!,
        bytesPerRow: image.planes.first.bytesPerRow,
      ),
    );
    try {
      final faces = await _faceDetector.processImage(input);
      if (!_active) return;
      if (faces.isEmpty) {
        _facialValence = 0.5;
        _facialTension = 0.5;
        _engagement = 0;
      } else {
        final face = faces.first;
        final smile = face.smilingProbability ?? 0.5;
        final eyesOpen =
            ((face.leftEyeOpenProbability ?? 0.5) +
                (face.rightEyeOpenProbability ?? 0.5)) /
            2;
        final yaw = face.headEulerAngleY ?? 0;
        final pitch = face.headEulerAngleX ?? 0;
        final facing = 1 - _clamp(math.sqrt(yaw * yaw + pitch * pitch) / 60);
        _facialValence = _clamp(smile);
        _facialTension = _clamp((1 - eyesOpen) * 0.7 + (1 - smile) * 0.3);
        _engagement = facing;
      }
      _samples.add(
        _AffectSample(
          _clock.elapsed,
          facialValence: _facialValence,
          facialTension: _facialTension,
          engagement: _engagement,
        ),
      );
      _trimSamples();
    } catch (_) {
      // A frame that cannot be analyzed is discarded in memory.
    } finally {
      _isAnalyzing = false;
    }
  }

  void _updateWindow() {
    if (!_active) return;
    final now = _clock.elapsed;
    final windowStart = now - const Duration(seconds: 10);
    final window = _samples
        .where((sample) => sample.at >= windowStart)
        .toList();
    final valence = _average(
      window.map((sample) => sample.facialValence).whereType<double>(),
      fallback: 0.5,
    );
    final arousal = _average(
      window.map((sample) => sample.motionArousal).whereType<double>(),
      fallback: 0.0,
    );
    final tension = _average(
      window.map((sample) => sample.facialTension).whereType<double>(),
      fallback: 0.5,
    );
    final engagement = _average(
      window.map((sample) => sample.engagement).whereType<double>(),
      fallback: 0.0,
    );
    _current = {
      'valence': valence,
      'arousal': arousal,
      'tension': tension,
      'engagement': engagement,
    };

    if (_baseline == null && now >= const Duration(seconds: 15)) {
      final baselineSamples = _samples
          .where((sample) => sample.at <= const Duration(seconds: 15))
          .toList();
      _baseline = {
        'valence': _average(
          baselineSamples
              .map((sample) => sample.facialValence)
              .whereType<double>(),
          fallback: valence,
        ),
        'arousal': _average(
          baselineSamples
              .map((sample) => sample.motionArousal)
              .whereType<double>(),
          fallback: arousal,
        ),
        'tension': _average(
          baselineSamples
              .map((sample) => sample.facialTension)
              .whereType<double>(),
          fallback: tension,
        ),
      };
    }

    if (_lastWindow == null ||
        DateTime.now().difference(_lastWindow!) >=
            const Duration(seconds: 10)) {
      _snapshots.add({'at_seconds': now.inSeconds, ..._current!});
      if (_snapshots.length > 18) _snapshots.removeAt(0);
      _lastWindow = DateTime.now();
    }
    notifyListeners();
  }

  void _trimSamples() {
    final cutoff = _clock.elapsed - const Duration(minutes: 3);
    _samples.removeWhere((sample) => sample.at < cutoff);
  }

  void _onSensorError(Object error) {
    _error = 'Motion sensors are unavailable. Text-only mode is active.';
    unawaited(stop());
  }

  String _permissionMessage(Object error) {
    if (error is CameraException && error.code.contains('Denied')) {
      return 'Camera access was denied. Text-only mode is active.';
    }
    return 'On-device sensing could not start. Text-only mode is active.';
  }

  double _average(Iterable<double> values, {required double fallback}) {
    final list = values.toList();
    if (list.isEmpty) return fallback;
    return _clamp(list.reduce((a, b) => a + b) / list.length);
  }

  double _clamp(double value) => value.clamp(0.0, 1.0).toDouble();

  String _signed(double value) =>
      '${value >= 0 ? '+' : ''}${value.toStringAsFixed(2)}';

  String _trendSummary(
    Map<String, double> baseline,
    Map<String, double> current,
  ) {
    final valence = current['valence']! - baseline['valence']!;
    final arousal = current['arousal']! - baseline['arousal']!;
    final tension = current['tension']! - baseline['tension']!;
    final changes = <String>[];
    if (arousal < -0.12) changes.add('lower motion arousal');
    if (tension < -0.12) changes.add('lower facial tension');
    if (valence > 0.12) changes.add('higher facial valence');
    if (changes.isEmpty) {
      return 'No clear sensor shift from the session baseline.';
    }
    return '${changes.join(' and ')} versus baseline over the recent window.';
  }

  @override
  void dispose() {
    _active = false;
    _windowTimer?.cancel();
    unawaited(_accelerometerSubscription?.cancel());
    unawaited(_gyroscopeSubscription?.cancel());
    final camera = _camera;
    _camera = null;
    if (camera != null) unawaited(_disposeCamera(camera));
    _clock.stop();
    unawaited(_faceDetector.close());
    super.dispose();
  }

  Future<void> _disposeCamera(CameraController camera) async {
    try {
      if (camera.value.isStreamingImages) await camera.stopImageStream();
    } catch (_) {
      // A failed stream stop must not prevent camera disposal.
    }
    try {
      await camera.dispose();
    } catch (_) {
      // Camera teardown must not block the rest of session cleanup.
    }
  }
}

class _AffectSample {
  const _AffectSample(
    this.at, {
    this.facialValence,
    this.motionArousal,
    this.facialTension,
    this.engagement,
  });

  final Duration at;
  final double? facialValence;
  final double? motionArousal;
  final double? facialTension;
  final double? engagement;
}
