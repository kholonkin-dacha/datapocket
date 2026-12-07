import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Manages the app's private local folders (`<appDocs>/folders/<name>`).
///
/// These folders are created by the user and can receive files shared from
/// other apps (Gmail, Telegram, ...). They live in the app sandbox and are only
/// reachable from within the app.
class LocalFoldersService {
  Future<Directory> _foldersRoot() async {
    final docs = await getApplicationDocumentsDirectory();
    final root = Directory('${docs.path}/folders');
    if (!await root.exists()) {
      await root.create(recursive: true);
    }
    return root;
  }

  /// The local directory for [name], created if it does not exist yet.
  Future<Directory> ensureFolder(String name) async {
    final safe = sanitizeFolderName(name);
    final root = await _foldersRoot();
    final dir = Directory('${root.path}/$safe');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Deletes the local folder [name] and all its files from disk.
  Future<void> deleteFolder(String name) async {
    final safe = sanitizeFolderName(name);
    final root = await _foldersRoot();
    final dir = Directory('${root.path}/$safe');
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }

  /// Cleans [raw] into a safe, single folder/file name.
  ///
  /// Replaces path separators and characters that are invalid on common file
  /// systems, collapses whitespace, and never returns an empty or dot-only
  /// name.
  static String sanitizeFolderName(String raw) {
    var name = raw.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    name = name.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (name.isEmpty || name == '.' || name == '..') return 'folder';
    return name;
  }

  /// A file name based on [desired] that does not collide with a file already
  /// present in [dir] (adds ` (1)`, ` (2)`, ... before the extension).
  static String uniqueFileName(Directory dir, String desired) {
    if (!File('${dir.path}/$desired').existsSync()) return desired;
    final dot = desired.lastIndexOf('.');
    final base = dot > 0 ? desired.substring(0, dot) : desired;
    final ext = dot > 0 ? desired.substring(dot) : '';
    var i = 1;
    while (true) {
      final candidate = '$base ($i)$ext';
      if (!File('${dir.path}/$candidate').existsSync()) return candidate;
      i++;
    }
  }

  /// A human-friendly file name for a file shared from another app.
  ///
  /// Keeps a meaningful [originalName] (adding an extension from [mimeType]
  /// when missing) and replaces generated names such as `IMG_1733…` or
  /// `FILE_…null` with `photo_…`, `video_…` or `file_…` plus a timestamp.
  static String suggestName(String originalName, String? mimeType) {
    final name = originalName.trim();
    final dot = name.lastIndexOf('.');
    var ext = dot > 0 ? name.substring(dot + 1).toLowerCase() : '';
    if (ext == 'null') ext = '';

    final generated = name.isEmpty ||
        RegExp(r'^(IMG|VID|FILE)_\d+', caseSensitive: false).hasMatch(name) ||
        RegExp(r'^\d+$').hasMatch(name);

    if (!generated) {
      if (ext.isEmpty) {
        final fromMime = _extFromMime(mimeType);
        return fromMime.isEmpty ? name : '$name.$fromMime';
      }
      return name;
    }

    final prefix = _prefixFromMime(mimeType);
    final extension = ext.isNotEmpty ? ext : _extFromMime(mimeType);
    final stamp = _timestamp(DateTime.now());
    return '${prefix}_$stamp.${extension.isEmpty ? 'bin' : extension}';
  }

  static String _prefixFromMime(String? mimeType) {
    final mime = (mimeType ?? '').toLowerCase();
    if (mime.startsWith('image/')) return 'photo';
    if (mime.startsWith('video/')) return 'video';
    if (mime.startsWith('audio/')) return 'audio';
    return 'file';
  }

  static String _extFromMime(String? mimeType) {
    if (mimeType == null) return '';
    final mime = mimeType.split(';').first.trim().toLowerCase();
    const known = <String, String>{
      'image/jpeg': 'jpg',
      'image/jpg': 'jpg',
      'image/png': 'png',
      'image/gif': 'gif',
      'image/webp': 'webp',
      'image/heic': 'heic',
      'image/bmp': 'bmp',
      'video/mp4': 'mp4',
      'video/quicktime': 'mov',
      'video/webm': 'webm',
      'video/3gpp': '3gp',
      'audio/mpeg': 'mp3',
      'audio/mp4': 'm4a',
      'audio/ogg': 'ogg',
      'application/pdf': 'pdf',
      'text/plain': 'txt',
      'application/zip': 'zip',
      'application/vnd.android.package-archive': 'apk',
    };
    final knownExt = known[mime];
    if (knownExt != null) return knownExt;
    final slash = mime.indexOf('/');
    if (slash < 0) return '';
    return mime.substring(slash + 1).replaceAll(RegExp(r'[^a-z0-9]'), '');
  }

  static String _timestamp(DateTime time) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${time.year}-${two(time.month)}-${two(time.day)}_'
        '${two(time.hour)}-${two(time.minute)}-${two(time.second)}';
  }
}
