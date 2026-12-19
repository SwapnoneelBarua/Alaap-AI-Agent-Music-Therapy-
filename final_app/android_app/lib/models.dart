/// Data models shared across the Alaap app.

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
    emotion: json['emotion'] as String? ?? 'Calm',
  );

  String get quadrantLabel {
    if (valence >= 0 && arousal >= 0) return 'Energized & positive';
    if (valence >= 0) return 'Calm & at ease';
    if (arousal >= 0) return 'Tense or activated';
    return 'Low energy or heavy';
  }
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
    required this.source,
    required this.reason,
    this.imageUrl,
  });

  final String id;
  final String name;
  final String artist;
  final String audioUrl;
  final String trackUrl;
  final String licenseUrl;
  final String phase;
  final String source;
  final String reason;
  final String? imageUrl;

  bool get playable => audioUrl.isNotEmpty;

  factory MusicTrack.fromJson(Map<String, dynamic> json) => MusicTrack(
    id: json['id']?.toString() ?? 'unknown',
    name: json['name'] as String? ?? 'Untitled track',
    artist: json['artist'] as String? ?? 'Unknown artist',
    audioUrl: json['audio_url'] as String? ?? '',
    trackUrl: json['url'] as String? ?? 'https://www.jamendo.com',
    licenseUrl: json['license_url'] as String? ?? '',
    phase: json['phase'] as String? ?? 'Match',
    source: json['source'] as String? ?? 'offline',
    reason: json['reason'] as String? ?? '',
    imageUrl: json['image'] as String?,
  );
}

class SupportResource {
  const SupportResource({required this.name, required this.detail});

  final String name;
  final String detail;

  factory SupportResource.fromJson(Map<String, dynamic> json) => SupportResource(
    name: json['name'] as String? ?? 'Support',
    detail: json['detail'] as String? ?? '',
  );
}

class SafetyInfo {
  const SafetyInfo({
    this.riskLevel = 'none',
    this.reason = '',
    this.needsHelpline = false,
    this.source = 'lexical',
  });

  final String riskLevel;
  final String reason;
  final bool needsHelpline;
  final String source;

  bool get elevated => riskLevel != 'none';
  bool get moderateOrAbove => riskLevel == 'moderate' || riskLevel == 'crisis';

  factory SafetyInfo.fromJson(Map<String, dynamic> json) => SafetyInfo(
    riskLevel: json['risk_level'] as String? ?? 'none',
    reason: json['reason'] as String? ?? '',
    needsHelpline: json['needs_helpline'] == true,
    source: json['source'] as String? ?? 'lexical',
  );
}

class ChatMessage {
  ChatMessage({
    required this.text,
    required this.isUser,
    this.safetyMode = false,
    this.safety = const SafetyInfo(),
    this.tracks = const [],
    this.sources = const [],
    DateTime? at,
  }) : at = at ?? DateTime.now();

  final String text;
  final bool isUser;
  final bool safetyMode;
  final SafetyInfo safety;
  final List<MusicTrack> tracks;
  final List<String> sources;
  final DateTime at;
}

class Checkin {
  const Checkin({
    required this.kind,
    required this.valence,
    required this.arousal,
    required this.emotion,
    this.sensorSnapshot,
    this.createdAt,
  });

  final String kind;
  final int valence;
  final int arousal;
  final String emotion;
  final Map<String, dynamic>? sensorSnapshot;
  final String? createdAt;

  MoodPoint get mood => MoodPoint(valence: valence, arousal: arousal, emotion: emotion);

  factory Checkin.fromJson(Map<String, dynamic> json) => Checkin(
    kind: json['kind'] as String? ?? 'before',
    valence: (json['valence'] as num?)?.round() ?? 0,
    arousal: (json['arousal'] as num?)?.round() ?? 0,
    emotion: json['emotion'] as String? ?? 'Calm',
    sensorSnapshot: (json['sensor_snapshot'] as Map?)?.cast<String, dynamic>(),
    createdAt: json['created_at'] as String?,
  );
}

class SensorTrend {
  const SensorTrend({required this.before, required this.after, required this.delta});

  final double before;
  final double after;
  final double delta;

  factory SensorTrend.fromJson(Map<String, dynamic> json) => SensorTrend(
    before: (json['before'] as num?)?.toDouble() ?? 0,
    after: (json['after'] as num?)?.toDouble() ?? 0,
    delta: (json['delta'] as num?)?.toDouble() ?? 0,
  );
}

class SelfReportShift {
  const SelfReportShift({
    required this.valenceDelta,
    required this.arousalDelta,
    required this.valenceDirection,
    required this.arousalDirection,
  });

  final int valenceDelta;
  final int arousalDelta;
  final String valenceDirection;
  final String arousalDirection;

  factory SelfReportShift.fromJson(Map<String, dynamic> json) => SelfReportShift(
    valenceDelta: (json['valence_delta'] as num?)?.round() ?? 0,
    arousalDelta: (json['arousal_delta'] as num?)?.round() ?? 0,
    valenceDirection: json['valence_direction'] as String? ?? 'steady',
    arousalDirection: json['arousal_direction'] as String? ?? 'steady',
  );
}

class ShiftResult {
  const ShiftResult({
    required this.available,
    required this.before,
    required this.after,
    required this.selfReport,
    required this.sensorTrends,
    required this.sensorNotes,
    required this.summary,
    required this.disclaimer,
    this.message,
  });

  final bool available;
  final Checkin? before;
  final Checkin? after;
  final SelfReportShift? selfReport;
  final Map<String, SensorTrend> sensorTrends;
  final List<String> sensorNotes;
  final String summary;
  final String disclaimer;
  final String? message;

  factory ShiftResult.fromJson(Map<String, dynamic> json) {
    final trendsRaw = (json['sensor_trends'] as Map?)?.cast<String, dynamic>() ?? const {};
    return ShiftResult(
      available: json['available'] == true,
      before: json['before'] is Map<String, dynamic>
          ? Checkin.fromJson(json['before'] as Map<String, dynamic>)
          : null,
      after: json['after'] is Map<String, dynamic>
          ? Checkin.fromJson(json['after'] as Map<String, dynamic>)
          : null,
      selfReport: json['self_report'] is Map<String, dynamic>
          ? SelfReportShift.fromJson(json['self_report'] as Map<String, dynamic>)
          : null,
      sensorTrends: trendsRaw.map(
        (key, value) => MapEntry(
          key,
          SensorTrend.fromJson((value as Map).cast<String, dynamic>()),
        ),
      ),
      sensorNotes: (json['sensor_notes'] as List? ?? const []).cast<String>(),
      summary: json['summary'] as String? ?? '',
      disclaimer: json['disclaimer'] as String? ?? '',
      message: json['message'] as String?,
    );
  }

  static const empty = ShiftResult(
    available: false,
    before: null,
    after: null,
    selfReport: null,
    sensorTrends: {},
    sensorNotes: [],
    summary: 'No sessions yet. Start a music therapy session to see your shift.',
    disclaimer: 'Non-clinical wellness estimate. Not a diagnosis or treatment.',
  );
}

class SessionRecord {
  const SessionRecord({
    required this.sessionId,
    required this.createdAt,
    required this.goal,
    required this.turns,
    this.baseline,
    this.after,
    this.valenceDelta,
    this.arousalDelta,
  });

  final String sessionId;
  final String createdAt;
  final String goal;
  final int turns;
  final MoodPoint? baseline;
  final MoodPoint? after;
  final int? valenceDelta;
  final int? arousalDelta;

  factory SessionRecord.fromJson(Map<String, dynamic> json) {
    final delta = (json['delta'] as Map?)?.cast<String, dynamic>();
    return SessionRecord(
      sessionId: json['session_id'] as String? ?? '',
      createdAt: json['created_at'] as String? ?? '',
      goal: json['goal'] as String? ?? 'settle',
      turns: (json['turns'] as num?)?.round() ?? 0,
      baseline: json['baseline'] is Map<String, dynamic>
          ? MoodPoint.fromJson(json['baseline'] as Map<String, dynamic>)
          : null,
      after: json['after'] is Map<String, dynamic>
          ? MoodPoint.fromJson(json['after'] as Map<String, dynamic>)
          : null,
      valenceDelta: (delta?['valence'] as num?)?.round(),
      arousalDelta: (delta?['arousal'] as num?)?.round(),
    );
  }
}

class ActiveSession {
  const ActiveSession({
    required this.id,
    required this.token,
    required this.expiresAt,
    required this.goal,
    required this.intervention,
    this.baseline,
  });

  final String id;
  final String token;
  final String expiresAt;
  final String goal;
  final String intervention;
  final MoodPoint? baseline;
}
