import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models.dart';
import 'ambient_light_service.dart';
import 'api_client.dart';
import 'face_sensor_service.dart';
import 'health_connect_source.dart';
import 'motion_sensor_service.dart';
import 'sensor_coordinator.dart';
import 'settings_store.dart';
import 'wearable_data_source.dart';

enum SessionPhase { idle, preCheckin, inSession, postCheckin, complete }

/// Top-level application state shared by all four tabs.
class AlaapController extends ChangeNotifier {
  AlaapController({
    SettingsStore? settingsStore,
    AlaapApi? api,
    SensorCoordinator? sensors,
  }) : _store = settingsStore ?? SettingsStore(),
       _api = api ?? AlaapApi(baseUrl: AppSettings.defaultServerUrl, appToken: AppSettings.defaultAppToken),
       sensors = sensors ?? SensorCoordinator() {
    this.sensors.addListener(_onSensorsChanged);
  }

  final SettingsStore _store;
  final AlaapApi _api;
  final SensorCoordinator sensors;
  final FaceSensorService faceService = FaceSensorService();
  final MotionSensorService motionService = MotionSensorService();
  final AmbientLightService ambientService = AmbientLightService();
  HealthConnectWearableSource? _healthSource;

  AppSettings get settings => _store.settings;
  AlaapApi get api => _api;

  bool initialized = false;
  HealthStatus health = HealthStatus.offline;
  bool checkingHealth = false;

  // Active session state
  SessionPhase phase = SessionPhase.idle;
  ActiveSession? session;
  MoodPoint? baseline;
  MoodPoint? afterMood;
  ShiftResult? shift;
  List<ChatMessage> messages = [];
  List<MusicTrack> tracks = [];
  String goal = 'settle';
  String intervention = 'guided_listening';
  bool busy = false;
  bool findingMusic = false;
  bool safetyVisible = false;
  SafetyInfo lastSafety = const SafetyInfo();
  String error = '';
  int turns = 0;

  // History
  List<SessionRecord> history = [];
  ShiftResult? lastShift;
  bool sensorsTabVisible = false;

  @override
  void dispose() {
    sensors.removeListener(_onSensorsChanged);
    faceService.removeListener(_onFace);
    motionService.removeListener(_onMotion);
    ambientService.removeListener(_onAmbient);
    faceService.dispose();
    motionService.dispose();
    ambientService.dispose();
    _api.close();
    super.dispose();
  }

  void _onSensorsChanged() => notifyListeners();

  Future<void> initialize() async {
    await _store.load();
    _applySettingsToServices();
    _configureWatchSource();
    _api.update(baseUrl: settings.serverUrl, appToken: settings.appToken);
    faceService.addListener(_onFace);
    motionService.addListener(_onMotion);
    ambientService.addListener(_onAmbient);
    initialized = true;
    notifyListeners();
    await refreshHealth();
    await loadHistory();
  }

  void _configureWatchSource() {
    if (settings.useMockWatch) {
      sensors.setWatchSource(MockWatchDataSource(baselineMode: settings.debugWatchMode));
    } else {
      _healthSource ??= HealthConnectWearableSource();
      sensors.setWatchSource(_healthSource!);
    }
  }

  void _onAmbient() {
    if (!ambientService.available) {
      sensors.markAmbientUnavailable();
      return;
    }
    sensors.markAmbientAvailable();
    sensors.setAmbientLight(ambientService.lux);
  }

  void _applySettingsToServices() {
    sensors.configure(
      face: settings.faceConsent,
      motion: settings.motionConsent,
      ambient: settings.ambientLightConsent,
      watch: settings.watchConsent,
      mockWatch: settings.useMockWatch,
      watchMode: settings.debugWatchMode,
    );
  }

  void _onFace() => sensors.setFaceReading(faceService.reading);
  void _onMotion() => sensors.setMotionReading(motionService.reading);

  Future<void> refreshHealth() async {
    checkingHealth = true;
    notifyListeners();
    health = await _api.health();
    checkingHealth = false;
    notifyListeners();
  }

  Future<void> loadHistory() async {
    try {
      history = await _api.history();
      if (history.isNotEmpty && lastShift == null) {
        // Best-effort preview of the most recent completed session.
      }
    } catch (_) {
      // History requires the server; keep local list empty when offline.
    }
    notifyListeners();
  }

  // --------------------------------------------------------------- settings
  Future<void> updateSettings(AppSettings next) async {
    await _store.save(next);
    _applySettingsToServices();
    _api.update(baseUrl: next.serverUrl, appToken: next.appToken);
    notifyListeners();
    await refreshHealth();
  }

  Future<bool> testConnection(String url, String token) async {
    final probe = AlaapApi(baseUrl: url, appToken: token);
    try {
      final result = await probe.health();
      return result.online;
    } finally {
      probe.close();
    }
  }

  Future<void> completeOnboarding({
    required bool face,
    required bool motion,
    required bool ambient,
    required bool watch,
  }) async {
    await updateSettings(
      settings.copyWith(
        faceConsent: face,
        motionConsent: motion,
        ambientLightConsent: ambient,
        watchConsent: watch,
        onboardingSeen: true,
      ),
    );
    await _syncSensors();
  }

  Future<void> setThemeMode(String mode) async {
    await updateSettings(settings.copyWith(themeMode: mode));
  }

  void setGoal(String value) {
    goal = value;
    notifyListeners();
  }

  void setIntervention(String value) {
    intervention = value;
    notifyListeners();
  }

  // ---------------------------------------------------------- sensor consent
  Future<void> setFaceConsent(bool value) async {
    await updateSettings(settings.copyWith(faceConsent: value));
    await _syncSensors();
  }

  Future<void> setMotionConsent(bool value) async {
    await updateSettings(settings.copyWith(motionConsent: value));
    await _syncSensors();
  }

  Future<void> setAmbientConsent(bool value) async {
    await updateSettings(settings.copyWith(ambientLightConsent: value));
    await _syncSensors();
  }

  Future<void> setWatchConsent(bool value) async {
    await updateSettings(settings.copyWith(watchConsent: value));
    await _syncSensors();
  }

  /// Starts/stops each consented sensor according to screen visibility.
  ///
  /// Camera and ambient light run only while the Sensors tab is visible; motion
  /// may also run during an active session. Unconsented sensors never start.
  Future<void> _syncSensors() async {
    final visible = sensorsTabVisible;

    if (visible && settings.faceConsent) {
      if (!faceService.isActive) await faceService.start();
    } else if (faceService.isActive) {
      await faceService.stop();
    }
    sensors.setFaceReading(faceService.reading);

    final wantMotion = settings.motionConsent && (visible || session != null);
    if (wantMotion) {
      if (!motionService.isActive) await motionService.start();
    } else if (motionService.isActive) {
      await motionService.stop();
    }
    sensors.setMotionReading(motionService.reading);

    if (visible && settings.ambientLightConsent) {
      if (!ambientService.active) await ambientService.start();
    } else {
      if (ambientService.active) await ambientService.stop();
      sensors.setAmbientLight(null);
    }

    if (settings.watchConsent) {
      await sensors.refreshWatch(phase: _watchPhase());
    } else {
      sensors.clearWatch();
    }
    notifyListeners();
  }

  Future<void> setUseMockWatch(bool value) async {
    await updateSettings(settings.copyWith(useMockWatch: value));
    _configureWatchSource();
    if (settings.watchConsent) await sensors.refreshWatch(phase: _watchPhase());
    notifyListeners();
  }

  Future<void> setDebugWatchMode(String mode) async {
    await updateSettings(settings.copyWith(debugWatchMode: mode));
    sensors.setWatchSource(MockWatchDataSource(baselineMode: mode));
    if (settings.watchConsent) await sensors.refreshWatch(phase: _watchPhase());
    notifyListeners();
  }

  /// Requests real Health Connect permissions and re-reads the watch source.
  Future<bool> requestHealthConnectAccess() async {
    final source = _healthSource ??= HealthConnectWearableSource();
    final granted = await source.requestPermissions();
    sensors.setWatchSource(source);
    await updateSettings(settings.copyWith(useMockWatch: false, watchConsent: true));
    await sensors.refreshWatch(phase: _watchPhase());
    notifyListeners();
    return granted;
  }

  String _watchPhase() {
    if (phase == SessionPhase.preCheckin || phase == SessionPhase.idle) return 'pre';
    if (phase == SessionPhase.inSession) return 'during';
    return 'post';
  }

  /// Called when the Sensors tab becomes visible / hidden to throttle sensors.
  Future<void> setSensorsTabVisible(bool visible) async {
    sensorsTabVisible = visible;
    await _syncSensors();
  }

  /// Stops active sensors when the app is backgrounded.
  Future<void> suspendSensors() async {
    await faceService.stop();
    await motionService.stop();
    await ambientService.stop();
    sensors.setFaceReading(faceService.reading);
    sensors.setMotionReading(motionService.reading);
    sensors.setAmbientLight(null);
    notifyListeners();
  }

  /// Re-applies consent and visibility rules when the app returns to foreground.
  Future<void> resumeSensors() async {
    await _syncSensors();
  }

  // ----------------------------------------------------------------- session
  Future<void> startSession({
    required MoodPoint mood,
    required String selectedGoal,
    required String selectedIntervention,
  }) async {
    busy = true;
    error = '';
    goal = selectedGoal;
    intervention = selectedIntervention;
    baseline = mood;
    afterMood = null;
    shift = null;
    turns = 0;
    messages = [];
    tracks = [];
    safetyVisible = false;
    lastSafety = const SafetyInfo();
    notifyListeners();
    try {
      final data = await _api.createSession(
        mood: mood,
        goal: goal,
        intervention: intervention,
        sensorSummary: sensors.buildSummary(),
      );
      final created = ActiveSession(
        id: data['session_id'] as String,
        token: data['session_token'] as String,
        expiresAt: data['expires_at'] as String? ?? '',
        goal: goal,
        intervention: intervention,
        baseline: mood,
      );
      session = created;
      messages = [
        ChatMessage(
          text: data['assistant_message'] as String? ?? 'Welcome to Alaap.',
          isUser: false,
        ),
      ];
      phase = SessionPhase.inSession;
      await _syncSensors();
      notifyListeners();
      // Preload mood-matched tracks quietly; failure is non-fatal.
      unawaited(fetchRecommendations());
    } catch (e) {
      error = e.toString();
      notifyListeners();
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> sendMessage(String raw) async {
    final message = raw.trim();
    final active = session;
    if (message.isEmpty || active == null || busy) return;
    error = '';
    busy = true;
    messages = [...messages, ChatMessage(text: message, isUser: true)];
    notifyListeners();
    try {
      final data = await _api.chat(
        sessionId: active.id,
        sessionToken: active.token,
        message: message,
        goal: goal,
        intervention: intervention,
        sensorSummary: sensors.buildSummary(),
      );
      final safety = SafetyInfo.fromJson(
        (data['safety'] as Map?)?.cast<String, dynamic>() ?? const {},
      );
      lastSafety = safety;
      safetyVisible = data['support_visible'] == true || safety.moderateOrAbove;
      turns = (data['turns'] as num?)?.round() ?? (turns + 1);
      final newTracks = _readTracks(data['tracks']);
      if (newTracks.isNotEmpty) tracks = newTracks;
      messages = [
        ...messages,
        ChatMessage(
          text: data['assistant_message'] as String? ?? '',
          isUser: false,
          safetyMode: data['safety_mode'] == true,
          safety: safety,
          tracks: newTracks,
          sources: (data['sources'] as List? ?? const []).cast<String>(),
        ),
      ];
      await _syncSensors();
    } catch (e) {
      error = e.toString();
      // Remove optimistic user bubble so retry doesn't duplicate.
      messages = messages.length > 0 && messages.last.isUser
          ? messages.sublist(0, messages.length - 1)
          : messages;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  List<MusicTrack> _readTracks(dynamic value) => value is List
      ? value.whereType<Map>().map((m) => MusicTrack.fromJson(m.cast<String, dynamic>())).toList()
      : const [];

  Future<void> fetchRecommendations({String? targetGoal}) async {
    final mood = baseline ?? const MoodPoint(valence: 0, arousal: 0, emotion: 'Calm');
    final active = session;
    findingMusic = true;
    notifyListeners();
    try {
      if (active != null) {
        final data = await _api.recommendMusic(
          valence: mood.valence,
          arousal: mood.arousal,
          goal: targetGoal ?? goal,
        );
        tracks = _readTracks(data['tracks']);
      } else {
        final data = await _api.recommendMusic(
          valence: mood.valence,
          arousal: mood.arousal,
          goal: targetGoal ?? goal,
        );
        tracks = _readTracks(data['tracks']);
      }
    } catch (e) {
      if (tracks.isEmpty) error = e.toString();
    } finally {
      findingMusic = false;
      notifyListeners();
    }
  }

  Future<void> saveCheckin({required String kind, required MoodPoint mood}) async {
    final active = session;
    if (active == null) return;
    busy = true;
    error = '';
    notifyListeners();
    try {
      await _api.checkin(
        sessionId: active.id,
        sessionToken: active.token,
        kind: kind,
        mood: mood,
        sensorSnapshot: sensors.snapshotForCheckin(),
      );
      if (kind == 'before') {
        baseline = mood;
        phase = SessionPhase.inSession;
      } else {
        afterMood = mood;
        await _syncSensors();
        shift = await _api.shift(sessionId: active.id, sessionToken: active.token);
        lastShift = shift;
        phase = SessionPhase.complete;
      }
      await loadHistory();
    } catch (e) {
      error = e.toString();
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> refreshShift() async {
    final active = session;
    if (active == null) return;
    try {
      shift = await _api.shift(sessionId: active.id, sessionToken: active.token);
      lastShift = shift;
      notifyListeners();
    } catch (e) {
      error = e.toString();
      notifyListeners();
    }
  }

  void returnToChat() {
    phase = SessionPhase.inSession;
    notifyListeners();
    unawaited(_syncSensors());
  }

  void requestPostCheckin() {
    phase = SessionPhase.postCheckin;
    notifyListeners();
  }

  Future<void> endSession() async {
    final active = session;
    if (active != null) {
      try {
        await _api.deleteSession(sessionId: active.id, sessionToken: active.token);
      } catch (_) {
        // Local cleanup still proceeds if server deletion fails.
      }
    }
    session = null;
    baseline = null;
    afterMood = null;
    shift = null;
    messages = [];
    tracks = [];
    safetyVisible = false;
    lastSafety = const SafetyInfo();
    error = '';
    turns = 0;
    phase = SessionPhase.idle;
    await _syncSensors();
    await loadHistory();
    notifyListeners();
  }

  // ----------------------------------------------------------------- privacy
  Future<Map<String, dynamic>> exportData() async {
    final payload = <String, dynamic>{
      'exported_at': DateTime.now().toIso8601String(),
      'disclaimer': 'Alaap data export. Non-clinical wellness estimates only.',
      'sessions': history
          .map(
            (item) => {
              'session_id': item.sessionId,
              'created_at': item.createdAt,
              'goal': item.goal,
              'turns': item.turns,
              'before': item.baseline?.toJson(),
              'after': item.after?.toJson(),
              'delta': {'valence': item.valenceDelta, 'arousal': item.arousalDelta},
            },
          )
          .toList(),
      'last_shift': shift == null
          ? null
          : {
              'summary': shift!.summary,
              'self_report': shift!.selfReport == null
                  ? null
                  : {
                      'valence_delta': shift!.selfReport!.valenceDelta,
                      'arousal_delta': shift!.selfReport!.arousalDelta,
                    },
              'sensor_trends': shift!.sensorTrends.map(
                (key, value) => MapEntry(key, {
                  'before': value.before,
                  'after': value.after,
                  'delta': value.delta,
                }),
              ),
            },
    };
    return payload;
  }

  Future<String> exportToFile() async {
    final file = await _store.exportFile(await exportData());
    return file.path;
  }

  Future<void> deleteAllHistory() async {
    await _api.deleteAllSessions();
    history = [];
    shift = null;
    lastShift = null;
    notifyListeners();
  }

  void clearError() {
    error = '';
    notifyListeners();
  }
}
