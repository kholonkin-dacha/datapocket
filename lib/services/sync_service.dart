import 'dart:io';

import 'package:dart_smb2/dart_smb2.dart';
import 'package:path_provider/path_provider.dart';

/// Progress of a single file during a sync run.
class SyncProgress {
  /// 1-based index of the file currently being processed.
  final int current;

  /// Total number of files to process.
  final int total;

  /// Share-relative path of the current file.
  final String name;

  const SyncProgress(this.current, this.total, this.name);
}

/// Outcome of a sync run.
class SyncResult {
  final int downloaded;
  final int skipped;
  final int deleted;
  final int errors;

  const SyncResult({
    this.downloaded = 0,
    this.skipped = 0,
    this.deleted = 0,
    this.errors = 0,
  });

  @override
  String toString() =>
      'скачано $downloaded, пропущено $skipped, удалено $deleted, '
      'ошибок $errors';
}

/// One-way "desktop -> phone" mirror of an SMB share into the app's private
/// storage (`<appDocs>/sync/<host>/<share>`).
///
/// The mirror is driven manually: [syncShare] downloads files that are missing
/// or changed and deletes local files that no longer exist on the server.
class SyncService {
  /// The local directory that mirrors [share] on [host], created if missing.
  Future<Directory> localRoot(String host, String share) async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/sync/$host/$share');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Deletes the local mirror of [share] on [host] and all its files.
  Future<void> deleteLocalRoot(String host, String share) async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/sync/$host/$share');
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }

  /// Mirrors the share [share] on [host] into the local root.
  ///
  /// Files are downloaded only when missing or changed; local files that are
  /// gone from the server are deleted. Per-file errors are counted and do not
  /// abort the run.
  Future<SyncResult> syncShare({
    required String host,
    required String share,
    String? user,
    String? password,
    void Function(SyncProgress progress)? onProgress,
    Smb2CancelToken? cancelToken,
  }) async {
    final root = await localRoot(host, share);
    final pool = await Smb2Pool.connect(
      host: host,
      share: share,
      user: user,
      password: password,
      workers: 2,
    );

    var downloaded = 0;
    var skipped = 0;
    var errors = 0;

    try {
      // 1. Walk the remote tree and collect the files to mirror.
      final files = <_RemoteFile>[];
      await _walkRemote(pool, '', files, cancelToken);
      final total = files.length;

      // 2. Download changed or missing files.
      var index = 0;
      for (final file in files) {
        cancelToken?.throwIfCancelled(path: file.path);
        index++;
        onProgress?.call(SyncProgress(index, total, file.path));

        final localPath = '${root.path}/${file.path}';
        final localFile = File(localPath);
        try {
          if (await _isUpToDate(localFile, file)) {
            skipped++;
            continue;
          }
          final parent = localPath.substring(0, localPath.lastIndexOf('/'));
          await Directory(parent).create(recursive: true);
          await pool.downloadToFile(file.path, localPath);
          downloaded++;
        } catch (_) {
          errors++;
        }
      }

      // 3. Remove local files that no longer exist remotely.
      final deleted = await _deleteExtras(root, files);

      return SyncResult(
        downloaded: downloaded,
        skipped: skipped,
        deleted: deleted,
        errors: errors,
      );
    } finally {
      await pool.disconnect();
    }
  }

  Future<void> _walkRemote(
    Smb2Pool pool,
    String path,
    List<_RemoteFile> out,
    Smb2CancelToken? cancelToken,
  ) async {
    final entries = await pool.listDirectory(path, cancelToken: cancelToken);
    for (final entry in entries) {
      final childPath = path.isEmpty ? entry.name : '$path/${entry.name}';
      if (entry.isDirectory) {
        await _walkRemote(pool, childPath, out, cancelToken);
      } else {
        out.add(_RemoteFile(childPath, entry.size, entry.stat.modified));
      }
    }
  }

  Future<bool> _isUpToDate(File local, _RemoteFile remote) async {
    if (!await local.exists()) return false;
    final stat = await local.stat();
    if (stat.size != remote.size) return false;
    // Compare to the second: file systems round modification times.
    final localMs = stat.modified.toUtc().millisecondsSinceEpoch ~/ 1000;
    final remoteMs = remote.modified.toUtc().millisecondsSinceEpoch ~/ 1000;
    return localMs >= remoteMs;
  }

  /// Deletes local files not present in [files] and prunes empty directories.
  Future<int> _deleteExtras(Directory root, List<_RemoteFile> files) async {
    final wanted = files.map((f) => f.path).toSet();
    var deleted = 0;

    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final relative =
          entity.path.substring(root.path.length + 1).replaceAll('\\', '/');
      if (wanted.contains(relative)) continue;
      try {
        await entity.delete();
        deleted++;
      } catch (_) {
        // A file we cannot delete is left in place.
        continue;
      }
    }

    // Prune now-empty directories, deepest first.
    final dirs = <Directory>[];
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is Directory) dirs.add(entity);
    }
    dirs.sort((a, b) => b.path.length.compareTo(a.path.length));
    for (final dir in dirs) {
      try {
        if ((await dir.list().toList()).isEmpty) {
          await dir.delete();
        }
      } catch (_) {
        // A directory we cannot inspect/delete is left in place.
        continue;
      }
    }

    return deleted;
  }
}

class _RemoteFile {
  final String path;
  final int size;
  final DateTime modified;

  const _RemoteFile(this.path, this.size, this.modified);
}
