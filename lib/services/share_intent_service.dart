import 'package:receive_sharing_intent/receive_sharing_intent.dart';

/// A file shared into the app from another app (Gmail, Telegram, ...).
///
/// [path] points to a real file in the plugin's cache; [name] is its base name.
class IncomingFile {
  final String path;
  final String name;
  final String? mimeType;

  const IncomingFile({required this.path, required this.name, this.mimeType});
}

/// Wraps `receive_sharing_intent` and exposes only the incoming files
/// (text/url shares are ignored).
class ShareIntentService {
  /// Incoming shares while the app is running.
  Stream<List<IncomingFile>> get stream =>
      ReceiveSharingIntent.instance.getMediaStream().map(_toFiles);

  /// The share(s) that launched the app, if any.
  Future<List<IncomingFile>> getInitial() async =>
      _toFiles(await ReceiveSharingIntent.instance.getInitialMedia());

  /// Marks the current share as consumed so it is not handled again.
  Future<void> reset() async {
    await ReceiveSharingIntent.instance.reset();
  }

  List<IncomingFile> _toFiles(List<SharedMediaFile> files) {
    final result = <IncomingFile>[];
    for (final file in files) {
      if (file.type == SharedMediaType.text || file.type == SharedMediaType.url) {
        continue;
      }
      result.add(IncomingFile(
        path: file.path,
        name: _baseName(file.path),
        mimeType: file.mimeType,
      ));
    }
    return result;
  }

  String _baseName(String path) {
    final slash = path.lastIndexOf(RegExp(r'[/\\]'));
    final name = slash < 0 ? path : path.substring(slash + 1);
    return name.isEmpty ? 'shared_file' : name;
  }
}
