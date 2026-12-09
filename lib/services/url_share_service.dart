import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'local_folders_service.dart';

/// What a shared link actually points to.
enum SharedLinkKind {
  /// A downloadable file (attachment or file-like content type).
  file,

  /// An HTML page (a viewer/web page, not a document).
  page,

  /// The resource needs auth or returned an error.
  unavailable,

  /// The type could not be determined (timeout / odd response).
  unknown,
}

/// Result of inspecting a shared URL.
class SharedLinkInfo {
  final Uri uri;
  final SharedLinkKind kind;
  final String? fileName;
  final String? contentType;
  final int? statusCode;

  const SharedLinkInfo({
    required this.uri,
    required this.kind,
    this.fileName,
    this.contentType,
    this.statusCode,
  });
}

/// Inspects a shared URL and saves either the actual file (when there is one)
/// or a small `.html` shortcut to the link.
class UrlShareService {
  final http.Client _client;

  UrlShareService({http.Client? client}) : _client = client ?? http.Client();

  static const Duration _timeout = Duration(seconds: 10);
  static const String _userAgent = 'DataMusicPocket/1.0';

  /// Checks [rawUrl] with a HEAD (falling back to a ranged GET) and classifies
  /// what it points to.
  Future<SharedLinkInfo> inspect(String rawUrl) async {
    Uri uri;
    try {
      uri = Uri.parse(rawUrl);
    } catch (_) {
      return SharedLinkInfo(uri: Uri(), kind: SharedLinkKind.unknown);
    }

    // Prefer a ranged GET: it returns real headers *and* the first bytes, the
    // most reliable way to tell a file from an HTML page.
    try {
      final request = _request('GET', uri)..headers['range'] = 'bytes=0-1023';
      final response = await _client.send(request).timeout(_timeout);
      final bytes = await _readPrefix(response.stream, 512);
      return _infoFrom(uri, response, bytes);
    } catch (_) {
      // Ranged GET failed (e.g. server rejects Range); fall back to HEAD.
    }

    try {
      final head = await _client.send(_request('HEAD', uri)).timeout(_timeout);
      await _abort(head);
      if (head.statusCode >= 200 && head.statusCode < 300) {
        return _infoFrom(uri, head, const <int>[]);
      }
    } catch (_) {
      // Ignore; report unknown below.
    }

    return SharedLinkInfo(uri: uri, kind: SharedLinkKind.unknown);
  }

  /// Reads up to [maxBytes] from [stream], then cancels it (no full download).
  Future<List<int>> _readPrefix(Stream<List<int>> stream, int maxBytes) async {
    final bytes = <int>[];
    try {
      await for (final chunk in stream) {
        bytes.addAll(chunk);
        if (bytes.length >= maxBytes) break;
      }
    } catch (_) {
      // Use whatever we managed to read.
    }
    return bytes.length > maxBytes ? bytes.sublist(0, maxBytes) : bytes;
  }

  http.Request _request(String method, Uri uri) {
    return http.Request(method, uri)
      ..followRedirects = true
      ..maxRedirects = 5
      ..headers['user-agent'] = _userAgent;
  }

  /// Cancels the response body so a HEAD/ranged probe does not download data.
  Future<void> _abort(http.StreamedResponse response) async {
    try {
      final subscription = response.stream.listen(
        (_) {},
        onError: (_) {},
        cancelOnError: true,
      );
      await subscription.cancel();
    } catch (_) {
      // Ignore: the connection is dropped on purpose.
    }
  }

  SharedLinkInfo _infoFrom(
    Uri uri,
    http.StreamedResponse response,
    List<int> firstBytes,
  ) {
    final contentType = response.headers['content-type'];
    final contentDisposition = response.headers['content-disposition'];
    return SharedLinkInfo(
      uri: uri,
      kind: classify(
        response.statusCode,
        contentType,
        contentDisposition,
        firstBytes: firstBytes,
      ),
      fileName: fileNameFromContentDisposition(contentDisposition),
      contentType: contentType,
      statusCode: response.statusCode,
    );
  }

  /// Downloads the file behind [info]'s URL into [dir] and returns the file.
  ///
  /// When [desiredName] is given it overrides the detected file name.
  Future<File> downloadFile(
    SharedLinkInfo info,
    Directory dir, {
    String? desiredName,
  }) async {
    final response = await _client
        .send(_request('GET', info.uri))
        .timeout(_timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      await _abort(response);
      throw HttpException('HTTP ${response.statusCode}', uri: info.uri);
    }

    final override = (desiredName ?? '').trim();
    final name = override.isNotEmpty
        ? override
        : _withExtension(
            fileNameFromContentDisposition(
                  response.headers['content-disposition'],
                ) ??
                info.fileName ??
                fileNameFromUri(info.uri) ??
                _fallbackName(response.headers['content-type']),
            response.headers['content-type'],
          );
    final safeName = LocalFoldersService.uniqueFileName(
      dir,
      LocalFoldersService.sanitizeFolderName(name),
    );
    final file = File('${dir.path}/$safeName');

    final sink = file.openWrite();
    try {
      await sink.addStream(response.stream);
    } finally {
      await sink.close();
    }
    return file;
  }

  /// Writes a small `.html` shortcut to [info]'s URL into [dir].
  ///
  /// When [desiredName] is given it overrides the detected name; [htmlTitle]
  /// sets the title of the generated page (localised by the caller).
  Future<File> saveLink(
    SharedLinkInfo info,
    Directory dir, {
    String? desiredName,
    String htmlTitle = 'Ссылка',
  }) async {
    final override = (desiredName ?? '').trim();
    final String base;
    if (override.isNotEmpty) {
      base = override;
    } else {
      final fromUrl = fileNameFromUri(info.uri);
      final host = info.uri.host.isEmpty ? 'link' : info.uri.host;
      var stem = (fromUrl == null || fromUrl.isEmpty) ? host : fromUrl;
      final dot = stem.lastIndexOf('.');
      if (dot > 0) stem = stem.substring(0, dot);
      base = '${LocalFoldersService.sanitizeFolderName(stem)}.html';
    }
    final name = LocalFoldersService.uniqueFileName(
      dir,
      LocalFoldersService.sanitizeFolderName(base),
    );
    final file = File('${dir.path}/$name');
    await file.writeAsString(
      linkShortcutHtml(info.uri.toString(), title: htmlTitle),
    );
    return file;
  }

  // ── Pure helpers (testable) ──────────────────────────────

  static final RegExp _urlPattern = RegExp(
    r'https?://\S+',
    caseSensitive: false,
  );

  /// Extracts the first `http(s)://` URL from arbitrary shared [text].
  static String? extractFirstUrl(String text) {
    final match = _urlPattern.firstMatch(text);
    if (match == null) return null;
    var url = match.group(0)!.trim();
    // Drop trailing punctuation that is usually not part of the URL.
    url = url.replaceAll(RegExp(r'[.,;:!?)\]}>]+$'), '');
    return url.isEmpty ? null : url;
  }

  /// Classifies a response as a file, an HTML page, unavailable or unknown.
  ///
  /// When [firstBytes] are provided, file "magic" signatures take priority:
  /// this catches servers that return a misleading Content-Type for a real file
  /// (e.g. a PDF served as `text/html`).
  static SharedLinkKind classify(
    int statusCode,
    String? contentType,
    String? contentDisposition, {
    List<int>? firstBytes,
  }) {
    if (statusCode < 200 || statusCode >= 300) {
      return SharedLinkKind.unavailable;
    }
    final disposition = (contentDisposition ?? '').toLowerCase();
    if (disposition.contains('attachment')) return SharedLinkKind.file;

    final bytes = firstBytes ?? const <int>[];
    if (bytes.isNotEmpty) {
      if (looksLikeFileBytes(bytes)) return SharedLinkKind.file;
      if (looksLikeHtmlBytes(bytes)) return SharedLinkKind.page;
    }

    final type = (contentType ?? '').toLowerCase();
    if (type.startsWith('text/html') || type.startsWith('application/xhtml')) {
      return SharedLinkKind.page;
    }
    if (type.isEmpty) return SharedLinkKind.unknown;
    return SharedLinkKind.file;
  }

  /// Whether [bytes] start with a known file signature (PDF, ZIP/office, image,
  /// audio, archive, ...).
  static bool looksLikeFileBytes(List<int> bytes) {
    if (bytes.length < 4) return false;
    bool at(int i, int v) => bytes.length > i && bytes[i] == v;

    // %PDF
    if (at(0, 0x25) && at(1, 0x50) && at(2, 0x44) && at(3, 0x46)) return true;
    // ZIP family: "PK" + 0x03/0x05/0x07 (zip, docx, xlsx, apk, ...)
    if (at(0, 0x50) &&
        at(1, 0x4B) &&
        (at(2, 0x03) || at(2, 0x05) || at(2, 0x07))) {
      return true;
    }
    // PNG
    if (at(0, 0x89) && at(1, 0x50) && at(2, 0x4E) && at(3, 0x47)) return true;
    // JPEG
    if (at(0, 0xFF) && at(1, 0xD8) && at(2, 0xFF)) return true;
    // GIF
    if (at(0, 0x47) && at(1, 0x49) && at(2, 0x46) && at(3, 0x38)) return true;
    // RIFF (wav, avi, webp)
    if (at(0, 0x52) && at(1, 0x49) && at(2, 0x46) && at(3, 0x46)) return true;
    // OggS
    if (at(0, 0x4F) && at(1, 0x67) && at(2, 0x67) && at(3, 0x53)) return true;
    // fLaC
    if (at(0, 0x66) && at(1, 0x4C) && at(2, 0x61) && at(3, 0x43)) return true;
    // Rar!
    if (at(0, 0x52) && at(1, 0x61) && at(2, 0x72) && at(3, 0x21)) return true;
    // 7z
    if (at(0, 0x37) && at(1, 0x7A) && at(2, 0xBC) && at(3, 0xAF)) return true;
    // MP3: "ID3"
    if (at(0, 0x49) && at(1, 0x44) && at(2, 0x33)) return true;
    // MP3 frame sync (0xFF 0xEx)
    if (at(0, 0xFF) && bytes.length > 1 && (bytes[1] & 0xE0) == 0xE0) {
      return true;
    }
    // MP4/M4A: "ftyp" at offset 4
    if (bytes.length >= 8 &&
        at(4, 0x66) &&
        at(5, 0x74) &&
        at(6, 0x79) &&
        at(7, 0x70)) {
      return true;
    }
    return false;
  }

  /// Whether [bytes] look like an HTML document.
  static bool looksLikeHtmlBytes(List<int> bytes) {
    if (bytes.isEmpty) return false;
    var i = 0;
    // UTF-8 BOM
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      i = 3;
    }
    while (i < bytes.length) {
      final c = bytes[i];
      if (c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D) {
        i++;
      } else {
        break;
      }
    }
    if (i >= bytes.length || bytes[i] != 0x3C) return false; // not '<'
    final end = (i + 64).clamp(0, bytes.length);
    final head = String.fromCharCodes(bytes.sublist(i, end)).toLowerCase();
    return head.startsWith('<!doctype html') ||
        head.startsWith('<html') ||
        head.startsWith('<head') ||
        head.contains('<html');
  }

  /// Extracts the `filename` from a `Content-Disposition` header value.
  static String? fileNameFromContentDisposition(String? header) {
    if (header == null || header.isEmpty) return null;

    // RFC 5987: filename*=UTF-8''name
    final star = RegExp(
      r"filename\*\s*=\s*([^;]+)",
      caseSensitive: false,
    ).firstMatch(header);
    if (star != null) {
      final value = star.group(1)!.trim();
      final encoded = value.split("''");
      if (encoded.length == 2) {
        final decoded = _tryDecode(encoded[1]);
        if (decoded != null && decoded.isNotEmpty) return decoded;
      }
      final quoted = RegExp(r"^[^']*'[^']*'(.*)$").firstMatch(value);
      if (quoted != null) {
        final decoded = _tryDecode(quoted.group(1)!);
        if (decoded != null && decoded.isNotEmpty) return decoded;
      }
    }

    final plain = RegExp(
      r'filename\s*=\s*"?([^";]+)"?',
      caseSensitive: false,
    ).firstMatch(header);
    return plain?.group(1)?.trim();
  }

  /// The last path segment of [uri] as a file name (decoded), if any.
  static String? fileNameFromUri(Uri uri) {
    if (uri.pathSegments.isEmpty) return null;
    final last = uri.pathSegments.last;
    if (last.isEmpty) return null;
    return _tryDecode(last) ?? last;
  }

  /// A reasonable default file name for [info] (editable in the UI).
  static String suggestedFileName(SharedLinkInfo info, {bool asLink = false}) {
    if (asLink) {
      final fromUrl = fileNameFromUri(info.uri);
      final host = info.uri.host.isEmpty ? 'link' : info.uri.host;
      var stem = (fromUrl == null || fromUrl.isEmpty) ? host : fromUrl;
      final dot = stem.lastIndexOf('.');
      if (dot > 0) stem = stem.substring(0, dot);
      return '${LocalFoldersService.sanitizeFolderName(stem)}.html';
    }
    final base =
        info.fileName ??
        fileNameFromUri(info.uri) ??
        _fallbackName(info.contentType);
    return LocalFoldersService.sanitizeFolderName(
      _withExtension(base, info.contentType),
    );
  }

  /// A conventional extension for [contentType], or null.
  static String? extensionForContentType(String? contentType) {
    final type = (contentType ?? '').toLowerCase().split(';').first.trim();
    const map = <String, String>{
      'application/pdf': 'pdf',
      'application/zip': 'zip',
      'application/octet-stream': 'bin',
      'text/plain': 'txt',
      'text/html': 'html',
      'image/jpeg': 'jpg',
      'image/png': 'png',
      'image/gif': 'gif',
      'image/webp': 'webp',
      'audio/mpeg': 'mp3',
      'audio/mp4': 'm4a',
      'audio/ogg': 'ogg',
      'audio/wav': 'wav',
      'audio/x-wav': 'wav',
      'application/msword': 'doc',
      'application/vnd.ms-excel': 'xls',
      'application/vnd.ms-powerpoint': 'ppt',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document':
          'docx',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet':
          'xlsx',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation':
          'pptx',
    };
    return map[type];
  }

  /// HTML for a small shortcut that redirects to [url] when opened.
  ///
  /// [title] is the page title, so the caller can localise it.
  static String linkShortcutHtml(String url, {String title = 'Ссылка'}) {
    final escaped = const HtmlEscape(HtmlEscapeMode.attribute).convert(url);
    final text = const HtmlEscape(HtmlEscapeMode.element).convert(url);
    final pageTitle = const HtmlEscape(HtmlEscapeMode.element).convert(title);
    return '<!DOCTYPE html>\n'
        '<html>\n'
        '<head>\n'
        '<meta charset="utf-8">\n'
        '<meta http-equiv="refresh" content="0; url=$escaped">\n'
        '<title>$pageTitle</title>\n'
        '</head>\n'
        '<body>\n'
        '<p><a href="$escaped">$text</a></p>\n'
        '</body>\n'
        '</html>\n';
  }

  static String _withExtension(String name, String? contentType) {
    if (name.contains('.')) return name;
    final ext = extensionForContentType(contentType);
    return ext == null ? name : '$name.$ext';
  }

  static String _fallbackName(String? contentType) {
    final now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    final base =
        'download_'
        '${now.year}${two(now.month)}${two(now.day)}_'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}';
    final ext = extensionForContentType(contentType);
    return ext == null ? base : '$base.$ext';
  }

  static String? _tryDecode(String value) {
    try {
      return Uri.decodeComponent(value);
    } catch (_) {
      return null;
    }
  }
}
