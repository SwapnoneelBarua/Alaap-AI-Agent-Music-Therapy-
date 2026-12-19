import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

/// Aggregated on-device face-expression wellness estimate.
///
/// Frames are analyzed at 1-2 FPS and discarded immediately. Only smoothed
/// numeric scores are retained in memory; nothing is stored or uploaded raw.
class FaceReading {
  const FaceReading({
    required this.smileProbability,
    required this.eyeOpenness,
    required this.headStability,
    required this.facesDetected,
    required this.status,
    this.message = '',
  });

  final double smileProbability;
  final double eyeOpenness;
  final double headStability;
  final int facesDetected;
  final FaceStatus status;
  final String message;

  static const off = FaceReading(
    smileProbability: 0,
    eyeOpenness: 0,
    headStability: 0,
    facesDetected: 0,
    status: FaceStatus.off,
  );
}

enum FaceStatus { active, off, permissionNeeded, unavailable }

/// Manages the front camera at a throttled analysis rate.
///
/// Call [start] only while the Sensors tab is visible (or an active check-in
/// explicitly enables it), and [stop] immediately when leaving.
class FaceSensorService extends ChangeNotifier {
  FaceDetector? _detector;
  CameraController? _camera;
  Timer? _windowTimer;

  bool _active = false;
  bool _analyzing = false;
  bool _permissionNeeded = false;
  bool _unavailable = false;
  String _message = '';
  DateTime? _lastAnalysis;

  double _smile = 0;
  double _eyes = 0;
  double _stability = 0;
  int _faces = 0;
  final List<_FaceSample> _samples = [];

  bool get isActive => _active;
  FaceReading get reading => FaceReading(
    smileProbability: _smile,
    eyeOpenness: _eyes,
    headStability: _stability,
    facesDetected: _faces,
    status: _active
        ? FaceStatus.active
        : (_permissionNeeded
              ? FaceStatus.permissionNeeded
              : (_unavailable ? FaceStatus.unavailable : FaceStatus.off)),
    message: _message,
  );

  Map<String, dynamic> toSummary() => {
    'smile_probability': double.parse(_smile.toStringAsFixed(3)),
    'eye_openness': double.parse(_eyes.toStringAsFixed(3)),
    'head_stability': double.parse(_stability.toStringAsFixed(3)),
  };

  Future<void> start() async {
    if (_active) return;
    _message = '';
    _permissionNeeded = false;
    _unavailable = false;
    try {
      final cameras = await availableCameras();
      CameraDescription? front;
      for (final camera in cameras) {
        if (camera.lensDirection == CameraLensDirection.front) {
          front = camera;
          break;
        }
      }
      if (front == null) {
        _unavailable = true;
        _message = 'No front camera found. Simulated mode is not used for face.';
        notifyListeners();
        return;
      }
      final controller = CameraController(
        front,
        ResolutionPreset.low,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.nv21,
      );
      _camera = controller;
      await controller.initialize();
      _detector = FaceDetector(
        options: FaceDetectorOptions(
          enableClassification: true,
          performanceMode: FaceDetectorMode.fast,
          minFaceSize: 0.15,
        ),
      );
      _active = true;
      await controller.startImageStream(_onFrame);
      _windowTimer = Timer.periodic(const Duration(seconds: 1), (_) => _updateWindow());
      notifyListeners();
    } on CameraException catch (error) {
      final code = error.code.toLowerCase();
      _permissionNeeded = code.contains('denied') || code.contains('permission');
      _unavailable = !_permissionNeeded;
      _message = _permissionNeeded
          ? 'Camera permission is needed to estimate expression.'
          : 'Camera is unavailable on this device.';
      await _teardown();
      notifyListeners();
    } catch (_) {
      _unavailable = true;
      _message = 'Camera sensing could not start on this device.';
      await _teardown();
      notifyListeners();
    }
  }

  void _onFrame(CameraImage image) {
    final now = DateTime.now();
    if (!_active || _analyzing) return;
    // Throttle to 1 FPS to keep low-end emulators cool.
    if (_lastAnalysis != null && now.difference(_lastAnalysis!) < const Duration(seconds: 1)) {
      return;
    }
    _lastAnalysis = now;
    _analyzing = true;
    unawaited(_analyze(image));
  }

  Future<void> _analyze(CameraImage image) async {
    final controller = _camera;
    final detector = _detector;
    if (!_active || controller == null || detector == null || image.planes.isEmpty) {
      _analyzing = false;
      return;
    }
    try {
      final format = InputImageFormatValue.fromRawValue(image.format.raw);
      final rotation = InputImageRotationValue.fromRawValue(
        controller.description.sensorOrientation,
      );
      if (format == null || rotation == null || format != InputImageFormat.nv21) {
        _analyzing = false;
        return;
      }
      final input = InputImage.fromBytes(
        bytes: image.planes.first.bytes,
        metadata: InputImageMetadata(
          size: Size(image.width.toDouble(), image.height.toDouble()),
          rotation: rotation,
          format: format,
          bytesPerRow: image.planes.first.bytesPerRow,
        ),
      );
      final faces = await detector.processImage(input);
      if (!_active) return;
      if (faces.isEmpty) {
        _faces = 0;
        _samples.add(const _FaceSample(smile: 0, eyes: 0, stability: 0));
      } else {
        final face = faces.first;
        final smile = (face.smilingProbability ?? 0).clamp(0.0, 1.0).toDouble();
        final eyes =
            ((face.leftEyeOpenProbability ?? 0) + (face.rightEyeOpenProbability ?? 0)) / 2;
        final yaw = face.headEulerAngleY ?? 0;
        final pitch = face.headEulerAngleX ?? 0;
        final angle = math.sqrt(yaw * yaw + pitch * pitch);
        final stability = (1 - (angle / 45)).clamp(0.0, 1.0).toDouble();
        _faces = faces.length;
        _samples.add(
          _FaceSample(
            smile: smile,
            eyes: eyes.clamp(0.0, 1.0).toDouble(),
            stability: stability,
          ),
        );
      }
      if (_samples.length > 20) _samples.removeAt(0);
    } catch (_) {
      // Unreadable frame is discarded immediately.
    } finally {
      _analyzing = false;
    }
  }

  void _updateWindow() {
    if (!_active) return;
    final recent = _samples.isEmpty ? const <_FaceSample>[] : _samples.sublist(_samples.length - 1);
    if (recent.isEmpty) return;
    final sample = recent.first;
    _smile = (_smile * 0.6) + (sample.smile * 0.4);
    _eyes = (_eyes * 0.6) + (sample.eyes * 0.4);
    _stability = (_stability * 0.6) + (sample.stability * 0.4);
    notifyListeners();
  }

  Future<void> stop() async {
    _active = false;
    await _teardown();
    notifyListeners();
  }

  Future<void> _teardown() async {
    _windowTimer?.cancel();
    _windowTimer = null;
    final controller = _camera;
    _camera = null;
    if (controller != null) {
      try {
        if (controller.value.isStreamingImages) await controller.stopImageStream();
      } catch (_) {}
      try {
        await controller.dispose();
      } catch (_) {}
    }
    final detector = _detector;
    _detector = null;
    if (detector != null) {
      try {
        await detector.close();
      } catch (_) {}
    }
    _analyzing = false;
  }

  @override
  void dispose() {
    _active = false;
    unawaited(_teardown());
    super.dispose();
  }
}

class _FaceSample {
  const _FaceSample({
    required this.smile,
    required this.eyes,
    required this.stability,
  });

  final double smile;
  final double eyes;
  final double stability;
}
