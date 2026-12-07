import 'dart:io';

/// Number of files and their total size (in bytes) under a directory.
class DirUsage {
  final int files;
  final int bytes;

  const DirUsage(this.files, this.bytes);

  @override
  String toString() => '$files файлов, $bytes Б';
}

/// Counts files and sums their size under [dir].
///
/// Unreadable entries are skipped; a missing/unreadable directory yields zeros.
Future<DirUsage> measureDirUsage(Directory dir) async {
  var files = 0;
  var bytes = 0;
  try {
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      files++;
      try {
        bytes += await entity.length();
      } catch (_) {
        // Skip a file whose size cannot be read.
      }
    }
  } catch (_) {
    // Ignore a directory that cannot be listed.
  }
  return DirUsage(files, bytes);
}

/// Formats [bytes] as B / KB / MB / GB.
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes Б';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.toStringAsFixed(1)} КБ';
  final mb = kb / 1024;
  if (mb < 1024) return '${mb.toStringAsFixed(1)} МБ';
  final gb = mb / 1024;
  return '${gb.toStringAsFixed(2)} ГБ';
}
