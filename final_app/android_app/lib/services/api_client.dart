import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models.dart';

class AlaapApiException implements Exception {
  const AlaapApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class HealthStatus {
  const HealthStatus({
    required this.online,
    required this.ollamaAvailable,
    required this.model,
    this.jamendoConfigured = false,
    this.ragAvailable = false,
    this.databaseStatus = 'unknown',
    this.message = '',
  });

  final bool online;
  final bool ollamaAvailable;
  final String model;
  final bool jamendoConfigured;
  final bool ragAvailable;
  final String databaseStatus;
  final String message;

  static const offline = HealthStatus(
    online: false,
    ollamaAvailable: false,
    model: '',
    message: 'Server unreachable',
  );
}

/// HTTP client for the Alaap local backend.
///
/// Sends `X-App-Token` on every request and a per-session `Authorization: Bearer`
/// header for session-scoped calls. Only aggregated sensor summaries are sent.
class AlaapApi {
  AlaapApi({
    required String baseUrl,
    required String appToken,
    http.Client? client,
  }) : _baseUrl = _normalize(baseUrl),
       _appToken = appToken,
       _client = client ?? http.Client();

  String _baseUrl;
  String _appToken;
  final http.Client _client;

  String get baseUrl => _baseUrl;

  void update({String? baseUrl, String? appToken}) {
    if (baseUrl != null) _baseUrl = _normalize(baseUrl);
    if (appToken != null) _appToken = appToken;
  }

  static String _normalize(String value) {
    var url = value.trim();
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'http://$url';
    }
    return url;
  }

  Map<String, String> _headers({String? sessionToken}) => {
    'Content-Type': 'application/json',
    'X-App-Token': _appToken,
    if (sessionToken != null) 'Authorization': 'Bearer $sessionToken',
  };

  Future<HealthStatus> health() async {
    try {
      final response = await _client
          .get(Uri.parse('$_baseUrl/health'))
          .timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) {
        return HealthStatus(
          online: false,
          ollamaAvailable: false,
          model: '',
          message: 'Server returned ${response.statusCode}',
        );
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return HealthStatus.offline;
      final ollama =
          (decoded['ollama'] as Map?)?.cast<String, dynamic>() ?? const {};
      final music =
          (decoded['music'] as Map?)?.cast<String, dynamic>() ?? const {};
      final retrieval =
          (decoded['retrieval'] as Map?)?.cast<String, dynamic>() ?? const {};
      final database =
          (decoded['database'] as Map?)?.cast<String, dynamic>() ?? const {};
      return HealthStatus(
        online: decoded['status'] == 'ok' || decoded['status'] == 'degraded',
        ollamaAvailable: ollama['available'] == true,
        model: ollama['model'] as String? ?? '',
        jamendoConfigured: music['jamendo_configured'] == true,
        ragAvailable: retrieval['index_available'] == true,
        databaseStatus: database['status'] as String? ?? 'unknown',
        message: decoded['status'] as String? ?? 'ok',
      );
    } catch (error) {
      return HealthStatus(
        online: false,
        ollamaAvailable: false,
        model: '',
        message: error is TimeoutException ? 'Timed out' : 'Server unreachable',
      );
    }
  }

  Future<Map<String, dynamic>> createSession({
    MoodPoint? mood,
    String goal = 'settle',
    String intervention = 'guided_listening',
    Map<String, dynamic>? sensorSummary,
  }) => _send(
    'POST',
    '/api/sessions',
    body: {
      if (mood != null) 'mood': mood.toJson(),
      'goal': goal,
      'intervention': intervention,
      if (sensorSummary != null && sensorSummary.isNotEmpty)
        'sensor_summary': sensorSummary,
    },
  );

  Future<Map<String, dynamic>> chat({
    required String sessionId,
    required String sessionToken,
    required String message,
    String? goal,
    String? intervention,
    Map<String, dynamic>? sensorSummary,
  }) => _send(
    'POST',
    '/api/sessions/$sessionId/chat',
    sessionToken: sessionToken,
    body: {
      'message': message,
      if (goal != null) 'goal': goal,
      if (intervention != null) 'intervention': intervention,
      if (sensorSummary != null && sensorSummary.isNotEmpty)
        'sensor_summary': sensorSummary,
    },
  );

  Future<Map<String, dynamic>> checkin({
    required String sessionId,
    required String sessionToken,
    required String kind,
    required MoodPoint mood,
    Map<String, dynamic>? sensorSnapshot,
  }) => _send(
    'POST',
    '/api/sessions/$sessionId/checkin',
    sessionToken: sessionToken,
    body: {
      'kind': kind,
      'valence': mood.valence,
      'arousal': mood.arousal,
      'emotion': mood.emotion,
      if (sensorSnapshot != null && sensorSnapshot.isNotEmpty)
        'sensor_snapshot': sensorSnapshot,
    },
  );

  Future<ShiftResult> shift({
    required String sessionId,
    required String sessionToken,
  }) async {
    final data = await _send(
      'GET',
      '/api/sessions/$sessionId/shift',
      sessionToken: sessionToken,
    );
    return ShiftResult.fromJson(data);
  }

  Future<Map<String, dynamic>> recommendMusic({
    required int valence,
    required int arousal,
    required String goal,
    int? targetValence,
    bool offline = false,
  }) => _send(
    'GET',
    '/api/music/recommend',
    query: {
      'valence': '$valence',
      'arousal': '$arousal',
      'goal': goal,
      if (targetValence != null) 'target_valence': '$targetValence',
      if (offline) 'offline': 'true',
    },
  );

  Future<List<SessionRecord>> history({int limit = 30}) async {
    final data = await _send(
      'GET',
      '/api/sessions/history',
      query: {'limit': '$limit'},
    );
    final raw = data['sessions'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((item) => SessionRecord.fromJson(item.cast<String, dynamic>()))
        .toList();
  }

  Future<void> deleteSession({
    required String sessionId,
    required String sessionToken,
  }) async {
    await _send(
      'DELETE',
      '/api/sessions/$sessionId',
      sessionToken: sessionToken,
    );
  }

  Future<int> deleteAllSessions() async {
    final data = await _send('DELETE', '/api/sessions');
    return (data['deleted_count'] as num?)?.round() ?? 0;
  }

  Future<List<SupportResource>> supportResources() async {
    final data = await _send('GET', '/api/support/resources');
    final raw = data['resources'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((item) => SupportResource.fromJson(item.cast<String, dynamic>()))
        .toList();
  }

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    String? sessionToken,
  }) async {
    final uri = Uri.parse('$_baseUrl$path').replace(queryParameters: query);
    try {
      late http.Response response;
      final headers = _headers(sessionToken: sessionToken);
      switch (method) {
        case 'GET':
          response = await _client
              .get(uri, headers: headers)
              .timeout(const Duration(seconds: 15));
        case 'DELETE':
          response = await _client
              .delete(uri, headers: headers)
              .timeout(const Duration(seconds: 15));
        default:
          response = await _client
              .post(uri, headers: headers, body: jsonEncode(body ?? const {}))
              .timeout(const Duration(seconds: 60));
      }
      dynamic decoded;
      try {
        decoded = response.body.isEmpty ? null : jsonDecode(response.body);
      } catch (_) {
        decoded = null;
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        String detail = 'Request failed (${response.statusCode}).';
        if (decoded is Map) {
          final rawDetail = decoded['detail'];
          if (rawDetail is String) {
            detail = rawDetail;
          } else if (rawDetail is List && rawDetail.isNotEmpty) {
            final first = rawDetail.first;
            if (first is Map && first['msg'] is String)
              detail = first['msg'] as String;
          }
        }
        throw AlaapApiException(detail, statusCode: response.statusCode);
      }
      if (decoded is! Map<String, dynamic>) {
        throw const AlaapApiException(
          'The server returned an unexpected response.',
        );
      }
      return decoded;
    } on AlaapApiException {
      rethrow;
    } on TimeoutException {
      throw AlaapApiException(
        'The server at $_baseUrl took too long to respond. Check that FastAPI is running.',
      );
    } catch (_) {
      throw AlaapApiException(
        'Could not reach Alaap at $_baseUrl. Start FastAPI and check the server URL in Settings.',
      );
    }
  }

  void close() => _client.close();
}
