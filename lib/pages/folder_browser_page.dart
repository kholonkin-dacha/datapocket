import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../services/sync_service.dart';

/// Browses the local mirror of a synced network share.
///
/// The folder is the app-private copy created by [SyncService]; files are
/// opened with the system's default viewer via `open_filex`.
class FolderBrowserPage extends StatefulWidget {
  final String host;
  final String share;

  const FolderBrowserPage({super.key, required this.host, required this.share});

  @override
  State<FolderBrowserPage> createState() => _FolderBrowserPageState();
}

class _FolderBrowserPageState extends State<FolderBrowserPage> {
  final SyncService _sync = SyncService();

  /// Current sub-path relative to the share root (`''` for the root).
  String _relative = '';
  List<FileSystemEntity> _entries = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load('');
  }

  Future<void> _load(String relative) async {
    setState(() {
      _loading = true;
    });

    final root = await _sync.localRoot(widget.host, widget.share);
    final dir = relative.isEmpty ? root : Directory('${root.path}/$relative');

    List<FileSystemEntity> entries;
    try {
      entries = await dir.list(followLinks: false).toList();
    } catch (_) {
      entries = [];
    }
    entries.sort((a, b) {
      final aDir = a is Directory;
      final bDir = b is Directory;
      if (aDir != bDir) return aDir ? -1 : 1;
      return _baseName(a.path).toLowerCase().compareTo(
            _baseName(b.path).toLowerCase(),
          );
    });

    if (!mounted) return;
    setState(() {
      _relative = relative;
      _entries = entries;
      _loading = false;
    });
  }

  void _goUp() {
    if (_relative.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    final slash = _relative.lastIndexOf('/');
    _load(slash < 0 ? '' : _relative.substring(0, slash));
  }

  String _baseName(String path) {
    final slash = path.lastIndexOf(RegExp(r'[/\\]'));
    return slash < 0 ? path : path.substring(slash + 1);
  }

  Future<void> _open(File file) async {
    final result = await OpenFilex.open(file.path);
    if (!mounted) return;
    if (result.type != ResultType.done) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось открыть файл: ${result.message}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = '\\\\${widget.host}\\${widget.share}';
    final crumb =
        _relative.isEmpty ? widget.share : '${widget.share}/$_relative';

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: IconButton(
          icon: Icon(_relative.isEmpty ? Icons.arrow_back : Icons.arrow_upward),
          onPressed: _goUp,
          tooltip: _relative.isEmpty ? 'Назад' : 'Вверх',
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 14)),
            Text(crumb, style: const TextStyle(fontSize: 11)),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _entries.isEmpty
              ? const Center(
                  child: Text('Папка пуста. Сначала синхронизируйте.'),
                )
              : ListView.separated(
                  itemCount: _entries.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final entity = _entries[index];
                    final name = _baseName(entity.path);

                    if (entity is Directory) {
                      final childRelative =
                          _relative.isEmpty ? name : '$_relative/$name';
                      return ListTile(
                        leading: const Icon(Icons.folder),
                        title: Text(name),
                        onTap: () => _load(childRelative),
                      );
                    }

                    if (entity is File) {
                      var size = 0;
                      try {
                        size = entity.lengthSync();
                      } catch (_) {
                        size = 0;
                      }
                      return ListTile(
                        leading: const Icon(Icons.insert_drive_file),
                        title: Text(name),
                        subtitle: Text(_formatSize(size)),
                        onTap: () => _open(entity),
                      );
                    }

                    return const SizedBox.shrink();
                  },
                ),
    );
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes Б';
    final kb = bytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(1)} КБ';
    final mb = kb / 1024;
    if (mb < 1024) return '${mb.toStringAsFixed(1)} МБ';
    final gb = mb / 1024;
    return '${gb.toStringAsFixed(2)} ГБ';
  }
}

