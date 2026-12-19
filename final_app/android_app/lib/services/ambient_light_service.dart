import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Optional ambient-light cue read from the device light sensor on-device.
///
/// sensors_plus does not expose the light sensor, so this uses a tiny native
/// EventChannel. Emulators without a light sensor report [available] = false
/// and the UI falls back to a clearly labeled simulated cue.
class AmbientLightService extends ChangeNotifier {
  AmbientLightService();

  static const _channel = EventChannel('com.alaap.alaap_app/ambient_light');

  StreamSubscription? _subscription;
  double? _lux;
  bool _available = true;
  bool _active = false;
  String _message = '';

  double? get lux => _lux;
  bool get available => _available;
  bool get active => _active;
  String get message => _message;

  Future<void> start() async {
    if (_active) return;
    _active = true;
    _available = true;
    _message = '';
    notifyListeners();
    try {
      _subscription = _channel.receiveBroadcastStream().listen(
        (event) {
          if (event is num) {
            _lux = event.toDouble().clamp(0.0, 20000.0).toDouble();
            _available = true;
            notifyListeners();
          }
        },
        onError: (Object error) {
          _available = false;
          _active = false;
          _message = 'No ambient light sensor found on this device.';
          notifyListeners();
        },
        cancelOnError: true,
      );
    } catch (_) {
      _available = false;
      _active = false;
      _message = 'Ambient light sensing is unavailable on this device.';
      notifyListeners();
    }
  }

  Future<void> stop() async {
    _active = false;
    await _subscription?.cancel();
    _subscription = null;
    _lux = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _active = false;
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}
