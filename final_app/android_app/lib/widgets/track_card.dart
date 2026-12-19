import 'dart:async';

import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models.dart';
import '../theme.dart';
import 'common.dart';

/// Inline "Now Playing / Recommended" card matched to the Iso-Principle phases
/// (Match -> Shift -> Sustain). Owns a single lightweight audio player.
class MusicTherapyCard extends StatefulWidget {
  const MusicTherapyCard({
    super.key,
    required this.tracks,
    required this.findingMusic,
    required this.onRefresh,
    this.compact = false,
    this.showHeading = true,
    this.showRefresh = true,
  });

  final List<MusicTrack> tracks;
  final bool findingMusic;
  final VoidCallback onRefresh;
  final bool compact;
  final bool showHeading;
  final bool showRefresh;

  @override
  State<MusicTherapyCard> createState() => _MusicTherapyCardState();
}

class _MusicTherapyCardState extends State<MusicTherapyCard> {
  final AudioPlayer _player = AudioPlayer();
  String? _currentId;
  String? _loadingId;
  bool _playing = false;
  String? _error;
  StreamSubscription<PlayerState>? _stateSub;

  @override
  void initState() {
    super.initState();
    _stateSub = _player.playerStateStream.listen((state) {
      if (!mounted) return;
      final done = state.processingState == ProcessingState.completed;
      if (done) {
        unawaited(_player.stop());
        setState(() {
          _playing = false;
          _loadingId = null;
        });
        return;
      }
      setState(() {
        _playing =
            state.playing && state.processingState != ProcessingState.idle;
        if (state.processingState == ProcessingState.ready) _loadingId = null;
      });
    });
  }

  @override
  void dispose() {
    unawaited(_stateSub?.cancel());
    unawaited(_player.dispose());
    super.dispose();
  }

  Future<void> _toggle(MusicTrack track) async {
    setState(() => _error = null);
    if (_currentId == track.id && _player.playing) {
      await _player.pause();
      return;
    }
    if (!track.playable) {
      await _openExternal(track.trackUrl);
      return;
    }
    try {
      if (_currentId == track.id) {
        await _player.play();
        return;
      }
      setState(() => _loadingId = track.id);
      await _player.stop();
      final duration = await _player.setUrl(track.audioUrl);
      if (duration == null && _player.processingState == ProcessingState.idle) {
        throw StateError('Audio stream could not be opened.');
      }
      if (!mounted) return;
      setState(() => _currentId = track.id);
      await _player.play();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingId = null;
        _currentId = null;
        _playing = false;
        _error =
            'Could not play "${track.name}" right now. You can open it on Jamendo instead.';
      });
    }
  }

  Future<void> _openExternal(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not open the link on this device.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tracks = widget.tracks;
    final hasPlayable = tracks.any((track) => track.playable);
    return AlaapCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.showHeading)
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.graphic_eq_rounded,
                    color: theme.colorScheme.primary,
                    size: 19,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Mood-matched listening',
                        style: theme.textTheme.titleSmall,
                      ),
                      Text(
                        'Match what is here, then gently shift toward your goal',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.showRefresh)
                  IconButton(
                    tooltip: 'Refresh recommendations',
                    onPressed: widget.findingMusic ? null : widget.onRefresh,
                    icon: widget.findingMusic
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh_rounded, size: 20),
                  ),
              ],
            ),
          if (tracks.isEmpty) ...[
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Text(
                widget.findingMusic ? 'Finding music that meets your mood…' : 'No tracks loaded yet. Ask Alaap for a song or tap refresh. Offline catalog works without internet.',
                style: theme.textTheme.bodySmall,
              ),
            ),
          ] else ...[
            const SizedBox(height: 12),
            SizedBox(
              height: widget.compact ? 172 : 184,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(right: 4),
                itemCount: tracks.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final track = tracks[index];
                  final active = _currentId == track.id;
                  final loading = _loadingId == track.id;
                  return _TrackTile(
                    track: track,
                    active: active,
                    playing: active && _playing,
                    loading: loading,
                    onTap: () => _toggle(track),
                    onOpen: () => _openExternal(track.trackUrl),
                    onOpenLicense: () => _openExternal(track.licenseUrl),
                  );
                },
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ] else if (!hasPlayable) ...[
              const SizedBox(height: 10),
              Text(
                'Offline catalog entries have no audio stream. Tap a card to explore on Jamendo when online.',
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 11),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _TrackTile extends StatelessWidget {
  const _TrackTile({
    required this.track,
    required this.active,
    required this.playing,
    required this.loading,
    required this.onTap,
    required this.onOpen,
    required this.onOpenLicense,
  });

  final MusicTrack track;
  final bool active;
  final bool playing;
  final bool loading;
  final VoidCallback onTap;
  final VoidCallback onOpen;
  final VoidCallback onOpenLicense;

  Color _phaseColor(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return switch (track.phase.toLowerCase()) {
      'shift' => scheme.tertiary,
      'sustain' => scheme.primary,
      _ =>
        Theme.of(context).brightness == Brightness.dark
            ? AlaapColors.darkSage
            : AlaapColors.lightSage,
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final phaseColor = _phaseColor(context);
    return Container(
      width: 228,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: active
            ? theme.colorScheme.primary.withValues(alpha: 0.1)
            : theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: active
              ? theme.colorScheme.primary
              : theme.colorScheme.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StatusPill(label: track.phase, color: phaseColor),
              const Spacer(),
              Text(
                track.source == 'jamendo' ? 'Jamendo' : 'Offline',
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 10),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            track.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(fontSize: 14),
          ),
          Text(
            track.artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(fontSize: 11.5),
          ),
          const SizedBox(height: 2),
          Wrap(
            spacing: 8,
            children: [
              if (track.trackUrl.isNotEmpty)
                _TrackLink(
                  label: 'Track',
                  onTap: onOpen,
                  color: theme.colorScheme.primary,
                ),
              if (track.licenseUrl.isNotEmpty)
                _TrackLink(
                  label: 'License',
                  onTap: onOpenLicense,
                  color: theme.colorScheme.primary,
                ),
            ],
          ),
          const Spacer(),
          Row(
            children: [
              Expanded(
                child: Text(
                  track.reason.isEmpty
                      ? 'Gentle match for this phase'
                      : track.reason,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 10.5,
                    height: 1.3,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Semantics(
                button: true,
                label: track.playable
                    ? (playing ? 'Pause ${track.name}' : 'Play ${track.name}')
                    : 'Open ${track.name} on Jamendo',
                child: IconButton.filledTonal(
                  onPressed: loading ? null : onTap,
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(
                    minWidth: 36,
                    minHeight: 36,
                  ),
                  padding: EdgeInsets.zero,
                  icon: loading
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          track.playable
                              ? (playing
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded)
                              : Icons.open_in_new_rounded,
                          size: 19,
                        ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TrackLink extends StatelessWidget {
  const _TrackLink({
    required this.label,
    required this.onTap,
    required this.color,
  });

  final String label;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Text(
      label,
      style: TextStyle(
        color: color,
        fontSize: 10,
        decoration: TextDecoration.underline,
      ),
    ),
  );
}
