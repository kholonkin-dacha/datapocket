import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';

/// Thin wrapper around [AudioPlayer] used by the backing-track player.
///
/// The player is deliberately **single-track**: it never advances to another
/// track on its own. Playback is controlled only by the user.
class AudioPlayerService {
  final AudioPlayer _player = AudioPlayer();

  bool _sessionConfigured = false;
  bool _disposed = false;

  /// The player state stream (used to detect the end of a track).
  Stream<PlayerState> get playerStateStream => _player.playerStateStream;

  /// The continuous playback position.
  Stream<Duration> get positionStream => _player.positionStream;

  /// The duration of the loaded track (null until known).
  Stream<Duration?> get durationStream => _player.durationStream;

  Duration get position => _player.position;
  Duration? get duration => _player.duration;
  bool get playing => _player.playing;

  /// Configures the audio session once, as a media/music session with audio
  /// focus, so Bluetooth (A2DP) output and normal media routing are used.
  Future<void> _ensureSession() async {
    if (_sessionConfigured) return;
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    _sessionConfigured = true;
  }

  /// Loads the file at [path] without starting playback.
  Future<Duration?> load(String path) async {
    await _ensureSession();
    return _player.setFilePath(path);
  }

  /// Starts (or resumes) playback.
  ///
  /// The returned future of [AudioPlayer.play] completes only when playback
  /// pauses, stops or ends, so it is intentionally **not** awaited here; the
  /// end of a track is detected through [playerStateStream].
  void play() {
    unawaited(_player.play());
  }

  /// Pauses playback, keeping the current position.
  Future<void> pause() => _player.pause();

  /// Pauses playback and rewinds to the beginning of the track.
  Future<void> stopAndRewind() async {
    await _player.pause();
    await _player.seek(Duration.zero);
  }

  /// Releases the underlying player.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _player.dispose();
  }
}
