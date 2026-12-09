import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../l10n/app_language_scope.dart';
import '../models/audio_track.dart';
import '../services/audio_player_service.dart';
import '../services/music_volume_service.dart';
import '../utils/audio_files.dart';
import '../widgets/language_toggle.dart';

/// The three user-facing player states that drive the button functions.
enum PlayerUiState { stopped, playing, paused }

/// Manual backing-track player.
///
/// Four large buttons change function depending on whether playback is active:
///
/// | Button | Stopped/Paused      | Playing            |
/// | ------ | ------------------- | ------------------ |
/// | A      | Previous track      | Volume +2%         |
/// | B      | Play / Resume       | Pause              |
/// | C      | Stop (rewind)       | Stop (rewind)      |
/// | D      | Next track          | Volume −2%         |
///
/// Playback is never chained: a finished track stops at its start.
class AudioPlayerPage extends StatefulWidget {
  final List<AudioTrack> tracks;
  final int initialIndex;

  /// Injectable for tests; a real service is created when omitted.
  final AudioPlayerService? playerService;
  final MusicVolumeService? volumeService;

  const AudioPlayerPage({
    super.key,
    required this.tracks,
    this.initialIndex = 0,
    this.playerService,
    this.volumeService,
  });

  @override
  State<AudioPlayerPage> createState() => _AudioPlayerPageState();
}

class _AudioPlayerPageState extends State<AudioPlayerPage>
    with WidgetsBindingObserver {
  late final AudioPlayerService _player;
  late final MusicVolumeService _volume;

  late int _index;
  PlayerUiState _state = PlayerUiState.stopped;

  Duration _position = Duration.zero;
  Duration? _duration;
  int _volumePercent = 100;

  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration?>? _durationSub;
  bool _handlingCompletion = false;

  AudioTrack get _track => widget.tracks[_index];

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, widget.tracks.length - 1).toInt();
    _player = widget.playerService ?? AudioPlayerService();
    _volume = widget.volumeService ?? MusicVolumeService();

    WidgetsBinding.instance.addObserver(this);
    _bindStreams();
    _loadTrack(_index);
  }

  void _bindStreams() {
    _stateSub = _player.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed) {
        _onCompleted();
      }
    });

    _positionSub = _player.positionStream.listen((position) {
      if (!mounted) return;
      setState(() {
        _position = position;
      });
    });

    _durationSub = _player.durationStream.listen((duration) {
      if (!mounted) return;
      setState(() {
        _duration = duration;
      });
    });
  }

  Future<void> _loadTrack(int index) async {
    setState(() {
      _index = index;
      _state = PlayerUiState.stopped;
      _position = Duration.zero;
      _duration = null;
    });
    try {
      await _player.load(_track.path);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.strings.trackOpenFailed(e))),
      );
    }
  }

  // ── Playback actions ──────────────────────────────────────

  Future<void> _play() async {
    if (_state == PlayerUiState.stopped) {
      // A finished/stopped track starts from the beginning.
      await _player.stopAndRewind();
    }
    _player.play();
    if (!mounted) return;
    setState(() {
      _state = PlayerUiState.playing;
    });
    // Align the logical volume with the device's current media volume.
    final volume = await _volume.syncFromDevice();
    if (!mounted) return;
    setState(() {
      _volumePercent = volume;
    });
  }

  Future<void> _pause() async {
    await _player.pause();
    if (!mounted) return;
    setState(() {
      _state = PlayerUiState.paused;
    });
  }

  Future<void> _stop() async {
    await _player.stopAndRewind();
    if (!mounted) return;
    setState(() {
      _state = PlayerUiState.stopped;
      _position = Duration.zero;
    });
  }

  Future<void> _previousTrack() async {
    if (_index > 0) await _loadTrack(_index - 1);
  }

  Future<void> _nextTrack() async {
    if (_index < widget.tracks.length - 1) await _loadTrack(_index + 1);
  }

  Future<void> _onCompleted() async {
    if (_handlingCompletion) return;
    _handlingCompletion = true;
    try {
      // End of the track: stop and rewind, never advance to the next one.
      await _player.stopAndRewind();
      if (!mounted) return;
      setState(() {
        _state = PlayerUiState.stopped;
        _position = Duration.zero;
      });
    } finally {
      _handlingCompletion = false;
    }
  }

  Future<void> _changeVolume({required bool increase}) async {
    final value = increase
        ? await _volume.increase()
        : await _volume.decrease();
    if (!mounted) return;
    setState(() {
      _volumePercent = value;
    });
  }

  // ── Button handlers (function depends on state) ───────────

  void _onButtonA() {
    if (_state == PlayerUiState.playing) {
      _changeVolume(increase: true);
    } else {
      _previousTrack();
    }
  }

  void _onButtonB() {
    if (_state == PlayerUiState.playing) {
      _pause();
    } else {
      _play();
    }
  }

  void _onButtonC() {
    _stop();
  }

  void _onButtonD() {
    if (_state == PlayerUiState.playing) {
      _changeVolume(increase: false);
    } else {
      _nextTrack();
    }
  }

  // ── Lifecycle: pause when the app goes to the background ──

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      if (_state == PlayerUiState.playing) {
        _pause();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stateSub?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _player.dispose();
    super.dispose();
  }

  // ── UI ────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final isPlaying = _state == PlayerUiState.playing;
    final canPrevious = _index > 0;
    final canNext = _index < widget.tracks.length - 1;

    return Scaffold(
      appBar: AppBar(
        title: Text(s.playerTitle),
        actions: const [LanguageToggle()],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Column(
            children: [
              _buildNowPlaying(context),
              const SizedBox(height: 8),
              if (isPlaying)
                Text(
                  s.volumeLabel(_volumePercent),
                  style: TextStyle(
                    fontSize: 14,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              const SizedBox(height: 12),
              Expanded(
                child: _buildControls(context, isPlaying, canPrevious, canNext),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNowPlaying(BuildContext context) {
    final theme = Theme.of(context);
    final total = _duration;
    final progress = total != null && total.inMilliseconds > 0
        ? (_position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;

    return Column(
      children: [
        Text(
          _track.title,
          style: theme.textTheme.headlineSmall,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),
        Text(
          '${_index + 1} / ${widget.tracks.length}',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        LinearProgressIndicator(
          value: progress.toDouble(),
          minHeight: 6,
          borderRadius: BorderRadius.circular(3),
        ),
        const SizedBox(height: 8),
        Text(
          '${formatDuration(_position)} / '
          '${total == null ? '--:--' : formatDuration(total)}',
          style: theme.textTheme.bodyMedium,
        ),
      ],
    );
  }

  Widget _buildControls(
    BuildContext context,
    bool isPlaying,
    bool canPrevious,
    bool canNext,
  ) {
    final theme = Theme.of(context);
    final s = context.strings;

    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _PlayerButton(
          icon: isPlaying ? Icons.volume_up : Icons.skip_previous,
          label: isPlaying ? s.volumeUp : s.previousTrack,
          color: theme.colorScheme.secondaryContainer,
          onPressed: isPlaying || canPrevious ? _onButtonA : null,
        ),
        Row(
          children: [
            Expanded(
              child: _PlayerButton(
                icon: isPlaying ? Icons.pause : Icons.play_arrow,
                label: isPlaying ? s.pause : s.play,
                color: theme.colorScheme.primaryContainer,
                onPressed: _onButtonB,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: _PlayerButton(
                icon: Icons.stop,
                label: s.stop,
                color: theme.colorScheme.errorContainer,
                onPressed: _onButtonC,
              ),
            ),
          ],
        ),
        _PlayerButton(
          icon: isPlaying ? Icons.volume_down : Icons.skip_next,
          label: isPlaying ? s.volumeDown : s.nextTrack,
          color: theme.colorScheme.secondaryContainer,
          onPressed: isPlaying || canNext ? _onButtonD : null,
        ),
      ],
    );
  }
}

/// A large, thumb-friendly player button (icon above a short label).
class _PlayerButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onPressed;

  const _PlayerButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = onPressed != null;

    return SizedBox(
      height: 108,
      child: Material(
        color: enabled ? color : theme.colorScheme.surfaceContainerHighest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: Colors.black87, width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(20),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 44,
                  color: enabled
                      ? theme.colorScheme.onSurface
                      : theme.disabledColor,
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: enabled
                        ? theme.colorScheme.onSurface
                        : theme.disabledColor,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
