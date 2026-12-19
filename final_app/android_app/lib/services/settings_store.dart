import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Per-sensor opt-in consent and app preferences persisted as JSON on device.
class AppSettings {
  AppSettings({
    this.serverUrl = defaultServerUrl,
    this.appToken = defaultAppToken,
    this.faceConsent = false,
    this.motionConsent = false,
    this.ambientLightConsent = false,
    this.watchConsent = false,
    this.useMockWatch = true,
    this.debugWatchMode = 'stressed',
    this.onboardingSeen = false,
    this.themeMode = 'system',
  });

  static const defaultServerUrl = String.fromEnvironment(
    'ALAAP_API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8000',
  );
  static const defaultAppToken = String.fromEnvironment(
    'ALAAP_APP_TOKEN',
    defaultValue: 'alaap-local-dev-token',
  );

  String serverUrl;
  String appToken;
  bool faceConsent;
  bool motionConsent;
  bool ambientLightConsent;
  bool watchConsent;
  bool useMockWatch;
  String debugWatchMode;
  bool onboardingSeen;
  String themeMode;

  AppSettings copyWith({
    String? serverUrl,
    String? appToken,
    bool? faceConsent,
    bool? motionConsent,
    bool? ambientLightConsent,
    bool? watchConsent,
    bool? useMockWatch,
    String? debugWatchMode,
    bool? onboardingSeen,
    String? themeMode,
  }) => AppSettings(
    serverUrl: serverUrl ?? this.serverUrl,
    appToken: appToken ?? this.appToken,
    faceConsent: faceConsent ?? this.faceConsent,
    motionConsent: motionConsent ?? this.motionConsent,
    ambientLightConsent: ambientLightConsent ?? this.ambientLightConsent,
    watchConsent: watchConsent ?? this.watchConsent,
    useMockWatch: useMockWatch ?? this.useMockWatch,
    debugWatchMode: debugWatchMode ?? this.debugWatchMode,
    onboardingSeen: onboardingSeen ?? this.onboardingSeen,
    themeMode: themeMode ?? this.themeMode,
  );

  Map<String, dynamic> toJson() => {
    'serverUrl': serverUrl,
    'appToken': appToken,
    'faceConsent': faceConsent,
    'motionConsent': motionConsent,
    'ambientLightConsent': ambientLightConsent,
    'watchConsent': watchConsent,
    'useMockWatch': useMockWatch,
    'debugWatchMode': debugWatchMode,
    'onboardingSeen': onboardingSeen,
    'themeMode': themeMode,
  };

  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
    serverUrl: json['serverUrl'] as String? ?? defaultServerUrl,
    appToken: json['appToken'] as String? ?? defaultAppToken,
    faceConsent: json['faceConsent'] == true,
    motionConsent: json['motionConsent'] == true,
    ambientLightConsent: json['ambientLightConsent'] == true,
    watchConsent: json['watchConsent'] == true,
    useMockWatch: json['useMockWatch'] as bool? ?? true,
    debugWatchMode: json['debugWatchMode'] as String? ?? 'stressed',
    onboardingSeen: json['onboardingSeen'] == true,
    themeMode: json['themeMode'] as String? ?? 'system',
  );
}

class SettingsStore {
  AppSettings _settings = AppSettings();
  File? _file;

  AppSettings get settings => _settings;

  Future<void> load() async {
    try {
      final dir = await getApplicationSupportDirectory();
      _file = File('${dir.path}${Platform.pathSeparator}alaap_settings.json');
      if (await _file!.exists()) {
        final raw = await _file!.readAsString();
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          _settings = AppSettings.fromJson(decoded);
        }
      }
    } catch (error) {
      debugPrint('Settings load skipped: $error');
    }
  }

  Future<void> save(AppSettings next) async {
    _settings = next;
    try {
      final file = _file;
      if (file == null) {
        final dir = await getApplicationSupportDirectory();
        _file = File('${dir.path}${Platform.pathSeparator}alaap_settings.json');
      }
      await _file!.writeAsString(jsonEncode(next.toJson()), flush: true);
    } catch (error) {
      debugPrint('Settings save skipped: $error');
    }
  }

  Future<File> exportFile(Map<String, dynamic> payload) async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File(
      '${dir.path}${Platform.pathSeparator}alaap_export_${DateTime.now().millisecondsSinceEpoch}.json',
    );
    await file.writeAsString(const JsonEncoder.withIndent('  ').convert(payload), flush: true);
    return file;
  }
}
