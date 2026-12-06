import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../services/local_folders_service.dart';
import '../utils/audio_files.dart';
import 'audio_player_page.dart';

/// Browses a local folder: either a synced network share or an app-local
/// folder.
///
/// The root directory is provided lazily by [loadRoot] (so it can be created on
/// demand); files are opened with the system's default viewer via
/// `open_filex`.
class FolderBrowserPage extends StatefulWidget {
  final String title;
  final Future<Directory> Function() loadRoot;

  const FolderBrowserPage({
    super.key,
    required this.title,
    required this.loadRoot,
  });

  @override
  State<FolderBrowserPage> createState() => _FolderBrowserPageState();
}

class _FolderBrowserPageState extends State<FolderBrowserPage> {
  /// Current sub-path relative to the root (`''` for the root).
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

    final root = await widget.loadRoot();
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
      return _baseName(a.path)
          .toLowerCase()
          .compareTo(_baseName(b.path).toLowerCase());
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

  /// Opens the in-app player with every audio file in the current directory.
  void _openPlayer(File file) {
    final tracks = audioTracksIn(
      _entries.whereType<File>().map((f) => f.path),
    );
    if (tracks.isEmpty) return;
    final index = tracks.indexWhere((t) => t.path == file.path);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AudioPlayerPage(
          tracks: tracks,
          initialIndex: index < 0 ? 0 : index,
        ),
      ),
    );
  }

  Future<void> _rename(File file) async {
    final currentName = _baseName(file.path);
    final controller = TextEditingController(text: currentName);
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Переименовать'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            labelText: 'Новое имя',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Переименовать'),
          ),
        ],
      ),
    );

    final trimmed = (raw ?? '').trim();
    if (trimmed.isEmpty) return;
    final newName = LocalFoldersService.sanitizeFolderName(trimmed);
    if (newName == currentName) return;

    final target = File('${file.parent.path}/$newName');
    if (await target.exists()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Файл с таким именем уже есть')),
      );
      return;
    }

    try {
      await file.rename(target.path);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось переименовать: $e')),
      );
      return;
    }
    if (!mounted) return;
    await _load(_relative);
  }

  Future<void> _deleteFile(File file) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить файл?'),
        content: Text(_baseName(file.path)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await file.delete();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось удалить: $e')),
      );
      return;
    }
    if (!mounted) return;
    await _load(_relative);
  }

  @override
  Widget build(BuildContext context) {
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
            Text(widget.title, style: const TextStyle(fontSize: 15)),
            if (_relative.isNotEmpty)
              Text(_relative, style: const TextStyle(fontSize: 11)),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _entries.isEmpty
              ? const Center(child: Text('Папка пуста.'))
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
                      final isAudio = isAudioFile(entity.path);
                      return ListTile(
                        leading: Icon(
                          isAudio ? Icons.music_note : Icons.insert_drive_file,
                        ),
                        title: Text(name),
                        subtitle: Text(_formatSize(size)),
                        onTap: () =>
                            isAudio ? _openPlayer(entity) : _open(entity),
                        trailing: PopupMenuButton<String>(
                          onSelected: (value) {
                            if (value == 'rename') _rename(entity);
                            if (value == 'delete') _deleteFile(entity);
                          },
                          itemBuilder: (context) => const [
                            PopupMenuItem(
                              value: 'rename',
                              child: Text('Переименовать'),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text('Удалить'),
                            ),
                          ],
                        ),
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
