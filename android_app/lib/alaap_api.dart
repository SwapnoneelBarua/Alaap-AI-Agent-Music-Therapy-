import 'dart:convert';

import 'package:http/http.dart' as http;

const apiBaseUrl = String.fromEnvironment(
  'ALAAP_API_BASE_URL',
  defaultValue: 'http://10.0.2.2:8000',
);

class MoodPoint {
  const MoodPoint({
    required this.valence,
    required this.arousal,
    required this.emotion,
  });

  final int valence;
  final int arousal;
  final String emotion;

  Map<String, dynamic> toJson() => {
    'valence': valence,
    'arousal': arousal,
    'emotion': emotion,
  };

  factory MoodPoint.fromJson(Map<String, dynamic> json) => MoodPoint(
    valence: (json['valence'] as num).round(),
    arousal: (json['arousal'] as num).round(),
    emotion: json['emotion'] as String,
  );
}

class MusicTrack {
  const MusicTrack({
    required this.id,
    required this.name,
    required this.artist,
    required this.audioUrl,
    required this.trackUrl,
    required this.licenseUrl,
    required this.phase,
    this.imageUrl,
  });

  final String id;
  final String name;
  final String artist;
  final String audioUrl;
  final String trackUrl;
  final String licenseUrl;
  final String phase;
  final String? imageUrl;

  factory MusicTrack.fromJson(Map<String, dynamic> json) => MusicTrack(
    id: json['id'].toString(),
    name: json['name'] as String? ?? 'Untitled track',
    artist: json['artist'] as String? ?? 'Unknown artist',
    audioUrl: json['audio_url'] as String? ?? '',
    trackUrl: json['url'] as String? ?? 'https://www.jamendo.com',
    licenseUrl: json['license_url'] as String? ?? '',
    phase: json['phase'] as String? ?? 'Jamendo suggestion',
    imageUrl: json['image'] as String?,
  );
}

class AlaapApi {
  AlaapApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  Future<Map<String, dynamic>> startSession(MoodPoint mood) =>
      _post('/api/sessions', {'mood': mood.toJson()});

  Future<Map<String, dynamic>> chat({
    required String sessionId,
    required String message,
    required String intervention,
    required String goal,
    Map<String, dynamic>? sensorTelemetry,
  }) => _post('/api/chat', {
    'session_id': sessionId,
    'message': message,
    'intervention': intervention,
    'goal': goal,
    ..._sensorTelemetryField(sensorTelemetry),
  });

  Future<List<MusicTrack>> findMusic(MoodPoint mood, String goal) async {
    final data = await _post('/api/music/search', {
      'mood': mood.toJson(),
      'goal': goal,
    });
    return _tracks(data['tracks']);
  }

  Future<Map<String, dynamic>> evaluate(String sessionId, MoodPoint mood) =>
      _post('/api/sessions/evaluation', {
        'session_id': sessionId,
        'mood': mood.toJson(),
      });

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body,
  ) async {
    final uri = Uri.parse('$apiBaseUrl$path');
    try {
      final response = await _client
          .post(
            uri,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 45));
      final decoded = jsonDecode(response.body);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final detail = decoded is Map ? decoded['detail'] : null;
        throw AlaapApiException(detail?.toString() ?? 'The request failed.');
      }
      if (decoded is! Map<String, dynamic>) {
        throw const AlaapApiException(
          'The API returned an unexpected response.',
        );
      }
      return decoded;
    } on AlaapApiException {
      rethrow;
    } catch (_) {
      throw AlaapApiException(
        'Could not reach Alaap at $apiBaseUrl. Start FastAPI and check the API address.',
      );
    }
  }

  List<MusicTrack> _tracks(dynamic value) => value is List
      ? value
            .whereType<Map<String, dynamic>>()
            .map(MusicTrack.fromJson)
            .toList()
      : const [];

  void close() => _client.close();
}

Map<String, dynamic> _sensorTelemetryField(
  Map<String, dynamic>? sensorTelemetry,
) => sensorTelemetry == null ? const {} : {'sensor_telemetry': sensorTelemetry};

class AlaapApiException implements Exception {
  const AlaapApiException(this.message);
  final String message;

  @override
  String toString() => message;
}
