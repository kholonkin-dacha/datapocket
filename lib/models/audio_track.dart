/// A single audio file available for playback in the player.
///
/// The title is derived from the file name (its extension is stripped) so the
/// player needs no extra metadata plugin; callers may still pass an explicit
/// [title] (e.g. a future tag reader).
class AudioTrack {
  /// Absolute path to the file on disk.
  final String path;

  /// Human-friendly title shown in the player.
  final String title;

  const AudioTrack({required this.path, required this.title});

  /// Builds a track from [path], deriving the title from the file name.
  factory AudioTrack.fromPath(String path, {String? title}) {
    return AudioTrack(path: path, title: title ?? _titleFromPath(path));
  }

  /// The file name without directory and extension.
  static String _titleFromPath(String path) {
    final slash = path.lastIndexOf(RegExp(r'[/\\]'));
    final name = slash < 0 ? path : path.substring(slash + 1);
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }

  @override
  String toString() => 'AudioTrack($title, $path)';
}
