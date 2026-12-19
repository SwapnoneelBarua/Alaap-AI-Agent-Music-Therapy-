import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'affective_sensor_service.dart';
import 'alaap_api.dart';

const _ink = Color(0xFF315B54);
const _teal = Color(0xFF28766E);
const _muted = Color(0xFF718780);
const _paper = Color(0xFFF3F7F2);
const _emotions = [
  'Calm',
  'Hopeful',
  'Joyful',
  'Tender',
  'Tired',
  'Anxious',
  'Heavy',
  'Frustrated',
];

void main() => runApp(const AlaapApp());

class AlaapApp extends StatelessWidget {
  const AlaapApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Alaap',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: _teal, surface: _paper),
      scaffoldBackgroundColor: _paper,
      appBarTheme: const AppBarTheme(
        backgroundColor: _paper,
        foregroundColor: _ink,
        elevation: 0,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: _teal,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
        ),
      ),
    ),
    home: const AlaapHome(),
  );
}

enum _Stage { checkIn, chat, evaluation, complete }

class _ChatEntry {
  const _ChatEntry({
    required this.text,
    required this.isUser,
    this.safety = false,
    this.sources = const [],
    this.tracks = const [],
  });

  final String text;
  final bool isUser;
  final bool safety;
  final List<String> sources;
  final List<MusicTrack> tracks;
}

class AlaapHome extends StatefulWidget {
  const AlaapHome({super.key});

  @override
  State<AlaapHome> createState() => _AlaapHomeState();
}

class _AlaapHomeState extends State<AlaapHome> with WidgetsBindingObserver {
  final _api = AlaapApi();
  final _sensing = AffectiveSensorService();
  final _composer = TextEditingController();
  final _scrollController = ScrollController();
  _Stage _stage = _Stage.checkIn;
  MoodPoint? _baseline;
  MoodPoint? _after;
  String? _sessionId;
  String _goal = 'settle';
  String _intervention = 'guided_listening';
  String _error = '';
  bool _busy = false;
  bool _findingMusic = false;
  bool _sensingPaused = true;
  bool _sensingConsent = false;
  List<_ChatEntry> _messages = [];
  List<MusicTrack> _standaloneTracks = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sensing.addListener(_onSensingChanged);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      if (_sensing.isActive) {
        _sensing.stop().then((_) {
          if (mounted) setState(() => _sensingPaused = true);
        });
      }
    }
  }

  void _onSensingChanged() {
    if (!mounted) return;
    if (_sensing.error != null && !_sensing.isActive) _sensingPaused = true;
    setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _api.close();
    _sensing.removeListener(_onSensingChanged);
    _sensing.dispose();
    _composer.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _begin(MoodPoint mood) async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await _sensing.stop();
      _sensing.resetSession();
      _sensingConsent = false;
      _sensingPaused = true;
      final data = await _api.startSession(mood);
      setState(() {
        _baseline = mood;
        _sessionId = data['session_id'] as String;
        _messages = [
          _ChatEntry(
            text: data['assistant_message'] as String? ?? 'Welcome to Alaap.',
            isUser: false,
          ),
        ];
        _stage = _Stage.chat;
      });
    } catch (error) {
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() async {
    final message = _composer.text.trim();
    final sessionId = _sessionId;
    if (message.isEmpty || sessionId == null || _busy) return;
    _composer.clear();
    setState(() {
      _error = '';
      _busy = true;
      _messages = [..._messages, _ChatEntry(text: message, isUser: true)];
    });
    _scrollToEnd();
    try {
      final data = await _api.chat(
        sessionId: sessionId,
        message: message,
        intervention: _intervention,
        goal: _goal,
        sensorTelemetry: _sensing.telemetry,
      );
      final tracks = _readTracks(data['tracks']);
      setState(() {
        _messages = [
          ..._messages,
          _ChatEntry(
            text: data['assistant_message'] as String? ?? '',
            isUser: false,
            safety: data['safety_mode'] == true,
            sources: (data['sources'] as List? ?? []).cast<String>(),
            tracks: tracks,
          ),
        ];
        if (tracks.isNotEmpty) _standaloneTracks = tracks;
      });
      _scrollToEnd();
    } catch (error) {
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<MusicTrack> _readTracks(dynamic value) => value is List
      ? value
            .whereType<Map<String, dynamic>>()
            .map(MusicTrack.fromJson)
            .toList()
      : const [];

  Future<void> _findMusic() async {
    final baseline = _baseline;
    if (baseline == null || _findingMusic) return;
    setState(() {
      _findingMusic = true;
      _error = '';
      _standaloneTracks = [];
    });
    try {
      final tracks = await _api.findMusic(baseline, _goal);
      setState(() {
        _standaloneTracks = tracks;
        if (tracks.isEmpty) {
          _error = 'No playable tracks came back. Try another focus.';
        }
      });
    } catch (error) {
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _findingMusic = false);
    }
  }

  Future<void> _finish(MoodPoint mood) async {
    final sessionId = _sessionId;
    if (sessionId == null) return;
    setState(() {
      _busy = true;
      _error = '';
    });
    await _sensing.stop();
    _sensingPaused = true;
    try {
      final data = await _api.evaluate(sessionId, mood);
      setState(() {
        _after = MoodPoint.fromJson(data['after'] as Map<String, dynamic>);
        _stage = _Stage.complete;
      });
    } catch (error) {
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reset() async {
    await _sensing.stop();
    setState(() {
      _stage = _Stage.checkIn;
      _baseline = null;
      _after = null;
      _sessionId = null;
      _goal = 'settle';
      _intervention = 'guided_listening';
      _error = '';
      _messages = [];
      _standaloneTracks = [];
      _sensingPaused = true;
      _sensingConsent = false;
    });
  }

  Future<void> _setSensingPaused(bool paused) async {
    if (paused) {
      await _sensing.stop();
      if (mounted) setState(() => _sensingPaused = true);
      return;
    }
    if (!_sensingConsent) {
      final consent = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Use on-device sensing?'),
          content: const Text(
            'Alaap will analyze camera frames and motion signals on this device during your session. Raw images and sensor readings are never saved, uploaded, or sent to the AI. Only summarized scores and trends are shared with Alaap’s therapist API. Sensing starts after your choice and stops when paused or when the session ends. These estimates are optional and are not a diagnosis.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep text only'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Enable sensing'),
            ),
          ],
        ),
      );
      if (consent != true) return;
      _sensingConsent = true;
    }
    try {
      await _sensing.start();
      if (mounted) setState(() => _sensingPaused = false);
    } catch (_) {
      if (mounted) setState(() => _sensingPaused = true);
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: const Row(
          children: [
            Icon(Icons.music_note_rounded, color: _teal),
            SizedBox(width: 7),
            Text('Alaap', style: TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
        actions: [
          if (_stage == _Stage.chat || _stage == _Stage.evaluation)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: Text(
                  _stage == _Stage.evaluation
                      ? '03 · Reflect'
                      : '02 · Choose a focus',
                  style: const TextStyle(color: _muted, fontSize: 12),
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: switch (_stage) {
          _Stage.checkIn => _checkInView(),
          _Stage.chat => _chatView(),
          _Stage.evaluation => _evaluationView(),
          _Stage.complete => _completeView(),
        },
      ),
    );
  }

  Widget _checkInView() => ListView(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
    children: [
      const Text(
        '01 · MOOD CHECK-IN',
        style: TextStyle(color: _muted, letterSpacing: 1.5, fontSize: 11),
      ),
      const SizedBox(height: 12),
      Text(
        'How are you arriving right now?',
        style: Theme.of(context).textTheme.headlineMedium
            ?.copyWith(color: _ink, fontWeight: FontWeight.w500),
      ),
      const SizedBox(height: 8),
      const Text(
        'There’s no right answer. Take a breath, then mark what feels close. You can change it at any time.',
        style: TextStyle(color: _muted, height: 1.5),
      ),
      const SizedBox(height: 22),
      _MoodPicker(onContinue: _begin, busy: _busy),
      const SizedBox(height: 12),
      const Text(
        'A reflection tool, not a diagnosis or a substitute for professional care.',
        textAlign: TextAlign.center,
        style: TextStyle(color: _muted, fontSize: 11),
      ),
      if (_error.isNotEmpty) ...[const SizedBox(height: 16), _ErrorBox(_error)],
    ],
  );

  Widget _chatView() => Column(
    children: [
      _sensingControls(),
      Expanded(
        child: ListView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          itemCount: _messages.length + (_busy ? 1 : 0),
          itemBuilder: (context, index) {
            if (_busy && index == _messages.length) {
              return const Padding(
                padding: EdgeInsets.all(12),
                child: Text(
                  'Alaap is taking a moment…',
                  style: TextStyle(color: _muted, fontSize: 12),
                ),
              );
            }
            return _MessageBubble(entry: _messages[index]);
          },
        ),
      ),
      if (_error.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
          child: _ErrorBox(_error),
        ),
      _focusControls(),
      _composerBar(),
    ],
  );

  Widget _sensingControls() => Container(
    margin: const EdgeInsets.fromLTRB(12, 6, 12, 4),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFE5ECE6)),
    ),
    child: Column(
      children: [
        Row(
          children: [
            Icon(
              _sensing.isActive
                  ? Icons.videocam_rounded
                  : Icons.videocam_off_rounded,
              size: 18,
              color: _sensing.isActive ? _teal : _muted,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                _sensing.isActive
                    ? (_sensing.baselineReady
                          ? 'Camera and motion active on device'
                          : 'Camera active · calibrating 15-second baseline')
                    : (_sensing.error ?? 'Text-only mode · sensing paused'),
                style: TextStyle(
                  color: _sensing.isActive ? _teal : _muted,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
        Material(
          color: Colors.transparent,
          child: SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('Pause sensing', style: TextStyle(fontSize: 13)),
            subtitle: Text(
              _sensingPaused
                  ? 'Sensing is off'
                  : 'Turn on to pause camera and motion analysis',
              style: const TextStyle(fontSize: 11, color: _muted),
            ),
            value: _sensingPaused,
            onChanged: _setSensingPaused,
          ),
        ),
      ],
    ),
  );

  Widget _focusControls() => Container(
    padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(top: BorderSide(color: Color(0xFFE5ECE6))),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'WHAT WOULD FEEL USEFUL?',
          style: TextStyle(color: _muted, fontSize: 10, letterSpacing: 1),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 5,
          children: [
            _goalChip('settle', 'Settle'),
            _goalChip('process', 'Process'),
            _goalChip('lift', 'Lift'),
          ],
        ),
        const SizedBox(height: 5),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('Guided listening'),
              selected: _intervention == 'guided_listening',
              onSelected: (_) =>
                  setState(() => _intervention = 'guided_listening'),
            ),
            ChoiceChip(
              label: const Text('Write it out'),
              selected: _intervention == 'songwriting',
              onSelected: (_) => setState(() => _intervention = 'songwriting'),
            ),
          ],
        ),
        Row(
          children: [
            TextButton.icon(
              onPressed: _findingMusic ? null : _findMusic,
              icon: _findingMusic
                  ? const SizedBox.square(
                      dimension: 15,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.queue_music_rounded),
              label: Text(_findingMusic ? 'Finding…' : 'Find music on Jamendo'),
            ),
            const Spacer(),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() => _stage = _Stage.evaluation),
              child: const Text('Finish check-in →'),
            ),
          ],
        ),
        if (_standaloneTracks.isNotEmpty) ...[
          const Divider(height: 8),
          SizedBox(
            height: 185,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: _standaloneTracks.length,
              itemBuilder: (context, index) => SizedBox(
                width: 275,
                child: Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: _TrackCard(track: _standaloneTracks[index]),
                ),
              ),
            ),
          ),
        ],
      ],
    ),
  );

  Widget _goalChip(String id, String label) => ChoiceChip(
    label: Text(label),
    selected: _goal == id,
    onSelected: (_) => setState(() => _goal = id),
    visualDensity: VisualDensity.compact,
  );

  Widget _composerBar() => Padding(
    padding: EdgeInsets.fromLTRB(
      12,
      7,
      12,
      MediaQuery.viewInsetsOf(context).bottom > 0 ? 8 : 12,
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: TextField(
            controller: _composer,
            minLines: 1,
            maxLines: 4,
            maxLength: 4000,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              counterText: '',
              hintText: 'Share whatever feels okay…',
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 12,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: const BorderSide(color: Color(0xFFE0E9E2)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: const BorderSide(color: Color(0xFFE0E9E2)),
              ),
            ),
            onSubmitted: (_) => _send(),
          ),
        ),
        const SizedBox(width: 8),
        IconButton.filled(
          onPressed: _busy ? null : _send,
          tooltip: 'Send message',
          icon: const Icon(Icons.arrow_upward_rounded),
          style: IconButton.styleFrom(
            backgroundColor: _teal,
            foregroundColor: Colors.white,
          ),
        ),
      ],
    ),
  );

  Widget _evaluationView() => ListView(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
    children: [
      _sensingControls(),
      const Text(
        '03 · REFLECT',
        style: TextStyle(color: _muted, letterSpacing: 1.5, fontSize: 11),
      ),
      const SizedBox(height: 10),
      Text(
        'How are you feeling now?',
        style: Theme.of(context).textTheme.headlineMedium
            ?.copyWith(color: _ink),
      ),
      const SizedBox(height: 6),
      const Text(
        'Check in again in your own words. Any shift, or no shift, is okay.',
        style: TextStyle(color: _muted, height: 1.45),
      ),
      const SizedBox(height: 18),
      _MoodPicker(
        initialMood: _baseline,
        continueLabel: _busy ? 'Saving…' : 'Save reflection',
        busy: _busy,
        onContinue: _finish,
      ),
      if (_error.isNotEmpty) ...[const SizedBox(height: 12), _ErrorBox(_error)],
      TextButton(
        onPressed: () => setState(() => _stage = _Stage.chat),
        child: const Text('Back to conversation'),
      ),
    ],
  );

  Widget _completeView() {
    final before = _baseline;
    final after = _after;
    if (before == null || after == null) return const SizedBox.shrink();
    final deltaValence = after.valence - before.valence;
    final deltaArousal = after.arousal - before.arousal;
    String signed(int value) => value > 0 ? '+$value' : '$value';
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
      children: [
        const Text(
          'SESSION REFLECTION',
          style: TextStyle(color: _muted, letterSpacing: 1.6, fontSize: 11),
        ),
        const SizedBox(height: 12),
        Text(
          'Thank you for checking in with yourself.',
          style: Theme.of(context).textTheme.headlineMedium
              ?.copyWith(color: _ink),
        ),
        const SizedBox(height: 8),
        const Text(
          'Whatever changed or stayed the same, you gave yourself a moment to notice.',
          style: TextStyle(color: _muted, height: 1.5),
        ),
        const SizedBox(height: 20),
        _MoodResult(title: 'Before', mood: before),
        const SizedBox(height: 10),
        _MoodResult(title: 'After', mood: after),
        const SizedBox(height: 12),
        Card(
          color: const Color(0xFFEAF3EC),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Your check-in shift',
                  style: TextStyle(color: _ink, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 5),
                Text(
                  'Valence ${signed(deltaValence)}  ·  Arousal ${signed(deltaArousal)}',
                  style: const TextStyle(color: _muted),
                ),
                const SizedBox(height: 8),
                const Text(
                  'This reflects your own before-and-after check-ins. It does not establish treatment effectiveness.',
                  style: TextStyle(color: _muted, fontSize: 11, height: 1.4),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: _reset,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Start a new check-in'),
        ),
      ],
    );
  }
}

class _MoodPicker extends StatefulWidget {
  const _MoodPicker({
    required this.onContinue,
    this.initialMood,
    this.continueLabel = 'Continue gently',
    this.busy = false,
  });

  final ValueChanged<MoodPoint> onContinue;
  final MoodPoint? initialMood;
  final String continueLabel;
  final bool busy;

  @override
  State<_MoodPicker> createState() => _MoodPickerState();
}

class _MoodPickerState extends State<_MoodPicker> {
  late double _valence = (widget.initialMood?.valence ?? 12).toDouble();
  late double _arousal = (widget.initialMood?.arousal ?? -8).toDouble();
  late String _emotion = widget.initialMood?.emotion ?? 'Calm';

  String get _description {
    if (_valence >= 0 && _arousal >= 0) return 'Upbeat & energized';
    if (_valence >= 0) return 'Calm & at ease';
    if (_arousal >= 0) return 'Tense or activated';
    return 'Low energy or heavy';
  }

  @override
  Widget build(BuildContext context) => Card(
    color: Colors.white,
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Any word feel close?',
            style: TextStyle(color: _ink, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 9),
          Wrap(
            spacing: 7,
            runSpacing: 0,
            children: _emotions
                .map(
                  (emotion) => ChoiceChip(
                    label: Text(emotion),
                    selected: emotion == _emotion,
                    onSelected: (_) => setState(() => _emotion = emotion),
                    visualDensity: VisualDensity.compact,
                  ),
                )
                .toList(),
          ),
          const Divider(height: 26),
          const Text(
            'Valence',
            style: TextStyle(color: _ink, fontWeight: FontWeight.w600),
          ),
          const Text(
            'Unpleasant  ←  How positive does it feel?  →  Pleasant',
            style: TextStyle(color: _muted, fontSize: 11),
          ),
          Slider(
            min: -100,
            max: 100,
            divisions: 200,
            value: _valence,
            label: _valence.round().toString(),
            onChanged: (value) => setState(() => _valence = value),
          ),
          const SizedBox(height: 5),
          const Text(
            'Arousal',
            style: TextStyle(color: _ink, fontWeight: FontWeight.w600),
          ),
          const Text(
            'Low energy  ←  How activated do you feel?  →  High energy',
            style: TextStyle(color: _muted, fontSize: 11),
          ),
          Slider(
            min: -100,
            max: 100,
            divisions: 200,
            value: _arousal,
            label: _arousal.round().toString(),
            onChanged: (value) => setState(() => _arousal = value),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: const Color(0xFFF0F5F0),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              '$_emotion  ·  $_description\nValence ${_valence.round()}  ·  Arousal ${_arousal.round()}',
              style: const TextStyle(color: _ink, height: 1.45),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: widget.busy
                  ? null
                  : () => widget.onContinue(
                      MoodPoint(
                        valence: _valence.round(),
                        arousal: _arousal.round(),
                        emotion: _emotion,
                      ),
                    ),
              child: Text(widget.continueLabel),
            ),
          ),
        ],
      ),
    ),
  );
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.entry});
  final _ChatEntry entry;

  @override
  Widget build(BuildContext context) {
    final alignment = entry.isUser
        ? Alignment.centerRight
        : Alignment.centerLeft;
    final background = entry.isUser ? _teal : const Color(0xFFF0F5F0);
    final foreground = entry.isUser ? Colors.white : _ink;
    return Align(
      alignment: alignment,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * .88,
        ),
        margin: const EdgeInsets.only(bottom: 11),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(22),
            topRight: const Radius.circular(22),
            bottomLeft: Radius.circular(entry.isUser ? 22 : 5),
            bottomRight: Radius.circular(entry.isUser ? 5 : 22),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (entry.safety)
              const Padding(
                padding: EdgeInsets.only(bottom: 6),
                child: Text(
                  'SAFETY SUPPORT',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10),
                ),
              ),
            Text(entry.text, style: TextStyle(color: foreground, height: 1.5)),
            if (entry.sources.isNotEmpty) ...[
              const SizedBox(height: 9),
              Text(
                'Background references: ${entry.sources.join(' · ')}',
                style: TextStyle(
                  color: foreground.withValues(alpha: .72),
                  fontSize: 10,
                ),
              ),
            ],
            if (entry.tracks.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (final track in entry.tracks)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _TrackCard(track: track),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TrackCard extends StatefulWidget {
  const _TrackCard({required this.track});
  final MusicTrack track;

  @override
  State<_TrackCard> createState() => _TrackCardState();
}

class _TrackCardState extends State<_TrackCard> {
  late final AudioPlayer _player = AudioPlayer();
  bool _loading = false;

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future<void> _togglePlayback() async {
    if (_loading || widget.track.audioUrl.isEmpty) return;
    if (_player.playing) {
      await _player.pause();
      return;
    }
    setState(() => _loading = true);
    try {
      if (_player.audioSource == null) {
        await _player.setUrl(widget.track.audioUrl);
      }
      await _player.play();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('This preview could not be played right now.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _open(String value) async {
    final uri = Uri.tryParse(value);
    if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) => Card(
    color: Colors.white,
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          if (widget.track.imageUrl != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(
                widget.track.imageUrl!,
                height: 48,
                width: 48,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => _musicIcon(),
              ),
            )
          else
            _musicIcon(),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.track.phase.toUpperCase(),
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 9,
                    letterSpacing: 1,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  widget.track.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  'by ${widget.track.artist} · Jamendo',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _muted, fontSize: 11),
                ),
                Wrap(
                  spacing: 12,
                  children: [
                    _LinkButton(
                      label: 'Track',
                      onPressed: () => _open(widget.track.trackUrl),
                    ),
                    if (widget.track.licenseUrl.isNotEmpty)
                      _LinkButton(
                        label: 'License',
                        onPressed: () => _open(widget.track.licenseUrl),
                      ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: _togglePlayback,
            tooltip: _player.playing ? 'Pause preview' : 'Play preview',
            icon: _loading
                ? const SizedBox.square(
                    dimension: 19,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    _player.playing
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                  ),
            color: _teal,
          ),
        ],
      ),
    ),
  );

  Widget _musicIcon() => Container(
    height: 48,
    width: 48,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(12),
      color: const Color(0xFFEDF5EF),
    ),
    child: const Icon(Icons.music_note_rounded, color: _teal),
  );
}

class _LinkButton extends StatelessWidget {
  const _LinkButton({required this.label, required this.onPressed});
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      minimumSize: Size.zero,
      padding: const EdgeInsets.symmetric(vertical: 4),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    child: Text(label, style: const TextStyle(fontSize: 11)),
  );
}

class _MoodResult extends StatelessWidget {
  const _MoodResult({required this.title, required this.mood});
  final String title;
  final MoodPoint mood;

  @override
  Widget build(BuildContext context) => Card(
    color: Colors.white,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title.toUpperCase(),
            style: const TextStyle(
              color: _muted,
              fontSize: 10,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 6),
          Text(mood.emotion, style: const TextStyle(color: _ink, fontSize: 18)),
          Text(
            'Valence ${mood.valence}  ·  Arousal ${mood.arousal}',
            style: const TextStyle(color: _muted, fontSize: 12),
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: (mood.valence + 100) / 200,
            minHeight: 7,
            borderRadius: BorderRadius.circular(20),
            color: _teal,
            backgroundColor: const Color(0xFFEAF0EB),
          ),
        ],
      ),
    ),
  );
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF4EF),
      border: Border.all(color: const Color(0xFFEACEC4)),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Text(
      message,
      style: const TextStyle(color: Color(0xFF8F4D40), fontSize: 12),
    ),
  );
}
