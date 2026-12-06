/// Helpers for recognising audio files and formatting playback positions.
library;

import '../models/audio_track.dart';

/// File extensions treated as playable audio (lower-case, without the dot).
const Set<String> audioExtensions = <String>{
  'mp3',
  'wav',
  'flac',
  'ogg',
  'oga',
  'aac',
  'm4a',
  'opus',
  'wma',
  'aif',
  'aiff',
};

/// The final path component of [path] (file or folder name).
String baseName(String path) {
  final slash = path.lastIndexOf(RegExp(r'[/\\]'));
  return slash < 0 ? path : path.substring(slash + 1);
}

/// The lower-case extension of [path] without the dot, or `''` when absent.
String extensionOf(String path) {
  final name = baseName(path);
  final dot = name.lastIndexOf('.');
  if (dot < 0 || dot == name.length - 1) return '';
  return name.substring(dot + 1).toLowerCase();
}

/// Whether [path] has a supported audio extension.
bool isAudioFile(String path) => audioExtensions.contains(extensionOf(path));

/// Audio tracks among [paths], preserving order and skipping non-audio files.
List<AudioTrack> audioTracksIn(Iterable<String> paths) => <AudioTrack>[
      for (final path in paths)
        if (isAudioFile(path)) AudioTrack.fromPath(path),
    ];

/// Formats [duration] as `mm:ss` (or `h:mm:ss` when it reaches an hour).
///
/// Negative durations are clamped to zero so the UI never shows negative time.
String formatDuration(Duration duration) {
  final total = duration.inSeconds < 0 ? 0 : duration.inSeconds;
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final seconds = total % 60;
  String two(int value) => value.toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:${two(minutes)}:${two(seconds)}';
  }
  return '${two(minutes)}:${two(seconds)}';
}
