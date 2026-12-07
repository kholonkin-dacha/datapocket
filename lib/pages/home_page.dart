import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../models/network_device.dart';
import '../services/local_folders_service.dart';
import '../services/network_scanner.dart';
import '../services/permissions_service.dart';
import '../services/settings_repository.dart';
import '../services/share_intent_service.dart';
import '../services/sync_service.dart';
import '../services/url_share_service.dart';
import '../utils/dir_usage.dart';
import '../utils/network_path.dart';
import 'folder_browser_page.dart';

/// The choice made when saving a shared link.
enum _LinkAction { saveFile, saveLink }


class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final SettingsRepository _settings = SettingsRepository();
  final NetworkScanner _scanner = NetworkScanner();
  final PermissionsService _permissions = PermissionsService();
  final SyncService _syncService = SyncService();
  final LocalFoldersService _localFolders = LocalFoldersService();
  final ShareIntentService _shareIntent = ShareIntentService();
  final UrlShareService _urlShare = UrlShareService();
  StreamSubscription<List<IncomingFile>>? _shareSub;
  StreamSubscription<String>? _shareTextSub;

  /// Per-folder sync status, keyed by the folder entry string.
  final Map<String, String> _syncStatus = {};

  /// Folder entries currently being synced.
  final Set<String> _syncing = {};

  final TextEditingController _folderController = TextEditingController();
  final TextEditingController _smbUserController = TextEditingController();
  final TextEditingController _smbPassController = TextEditingController();

  List<String> _folders = [];
  int? _selectedIndex;

  /// The phone's Wi-Fi IP, used both for display and for scanning.
  String? _deviceIp;
  String _ipLabel = 'IP не определён';

  // ── Network scanning state ────────────────────────────────
  List<NetworkDevice> _foundDevices = [];
  bool _isScanning = false;
  String _scanStatus = '';
  final Set<String> _expandedDevices = {};

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
    _loadFolders();
    _loadSmbUser();
    _refreshIp();

    _shareSub = _shareIntent.stream.listen(
      _onIncomingFiles,
      onError: (_) {},
    );
    _shareTextSub = _shareIntent.textStream.listen(
      _onIncomingText,
      onError: (_) {},
    );
    _handleInitialShare();
  }

  @override
  void dispose() {
    _shareSub?.cancel();
    _shareTextSub?.cancel();
    WakelockPlus.disable();
    _folderController.dispose();
    _smbUserController.dispose();
    _smbPassController.dispose();
    super.dispose();
  }

  // ── Storage ──────────────────────────────────────────────

  Future<void> _loadFolders() async {
    final folders = await _settings.loadFolders();
    if (!mounted) return;
    setState(() {
      _folders = folders;
      _selectedIndex = null;
    });
  }

  Future<void> _saveFolders() => _settings.saveFolders(_folders);

  Future<void> _loadSmbUser() async {
    final user = await _settings.loadSmbUser();
    if (!mounted) return;
    setState(() {
      _smbUserController.text = user;
    });
  }

  Future<void> _saveSmbUser() => _settings.saveSmbUser(_smbUserController.text);

  // ── IP & network ─────────────────────────────────────────

  Future<void> _refreshIp() async {
    setState(() {
      _ipLabel = 'Ищу...';
    });

    try {
      final ip = await NetworkInfo().getWifiIP();
      if (!mounted) return;
      setState(() {
        _deviceIp = (ip == null || ip == 'null') ? null : ip;
        _ipLabel = _deviceIp ?? 'Wi-Fi IP не найден (телефон не в Wi-Fi?)';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _deviceIp = null;
        _ipLabel = 'Ошибка: $e';
      });
    }
  }

  void _toggleDeviceExpansion(String ip) {
    setState(() {
      if (_expandedDevices.contains(ip)) {
        _expandedDevices.remove(ip);
      } else {
        _expandedDevices.add(ip);
      }
    });
  }

  // ── Scan ─────────────────────────────────────────────────

  Future<void> _scanNetwork() async {
    // Permissions first: without them getWifiIP() may return null on some
    // Android versions.
    if (!await _permissions.ensureLocalNetworkAccess()) {
      if (!mounted) return;
      setState(() {
        _scanStatus =
            'Нет доступа к локальной сети. Разрешите его в настройках.';
      });
      await _permissions.openSettings();
      return;
    }

    if (!await _permissions.hasConnection()) {
      if (!mounted) return;
      setState(() {
        _scanStatus = 'Нет подключения к сети';
      });
      return;
    }

    // Refresh the IP as part of the scan, so no separate button is needed:
    // pressing "Найти в сети" always works with the current IP.
    await _refreshIp();
    if (!mounted) return;
    if (_deviceIp == null) {
      setState(() {
        _scanStatus = 'Не удалось определить IP. Проверьте подключение к Wi-Fi';
      });
      return;
    }

    await _saveSmbUser();
    if (!mounted) return;

    setState(() {
      _isScanning = true;
      _foundDevices = [];
      _expandedDevices.clear();
      _selectedIndex = null;
      _scanStatus = 'Сканирование...';
    });

    try {
      final devices = await _scanner.scanSubnet(
        _deviceIp,
        onProgress: (scanned, total) {
          if (!mounted) return;
          final progress = _percent(scanned, total);
          setState(() {
            _scanStatus = 'Проверка $scanned/$total IP ($progress%)';
          });
        },
        onBatch: (found) {
          if (!mounted) return;
          setState(() {
            _foundDevices = found;
          });
        },
      );

      if (devices.isNotEmpty) {
        if (mounted) {
          setState(() {
            _scanStatus =
                'Получение списка шар (${devices.length} устройств)...';
          });
        }

        await _scanner.listSharesBatch(
          devices,
          user: _smbUserController.text.isEmpty
              ? null
              : _smbUserController.text,
          password: _smbPassController.text.isEmpty
              ? null
              : _smbPassController.text,
        );

        if (mounted) {
          setState(() {
            _scanStatus =
                'Найдено устройств: ${devices.length}. '
                'Нажмите на устройство для просмотра шар.';
          });
        }
      } else if (mounted) {
        setState(() {
          _scanStatus = 'Устройства не найдены';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _scanStatus = 'Ошибка сканирования: $e';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isScanning = false;
        });
      }
    }
  }

  /// Percentage of [scanned] out of [total], guarding against a zero total.
  int _percent(int scanned, int total) =>
      total == 0 ? 0 : (scanned * 100 ~/ total);

  // ── Folder operations ────────────────────────────────────

  Future<void> _addFolder() async {
    final raw = _folderController.text.trim();
    if (raw.isEmpty) return;

    final name = LocalFoldersService.sanitizeFolderName(raw);

    // Reject duplicates of an existing local folder (case-insensitive).
    final exists = _folders.any(
      (f) => isNetworkPath(f) == false && f.toLowerCase() == name.toLowerCase(),
    );
    if (exists) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Папка "$name" уже есть')),
      );
      return;
    }

    try {
      await _localFolders.ensureFolder(name);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось создать папку: $e')),
      );
      return;
    }

    if (!mounted) return;
    setState(() {
      _folders.add(name);
    });
    _saveFolders();
    _folderController.clear();
  }

  Future<void> _deleteSelected() async {
    final index = _selectedIndex;
    if (index == null) return;
    final entry = _folders[index];
    final network = isNetworkPath(entry);

    // Resolve the directory holding the files and measure what will be freed.
    Directory? dir;
    try {
      if (network) {
        final parsed = parseNetworkPath(entry);
        if (parsed != null) {
          dir = await _syncService.localRoot(parsed.$1, parsed.$2);
        }
      } else {
        dir = await _localFolders.ensureFolder(entry);
      }
    } catch (_) {
      dir = null;
    }
    final usage =
        dir == null ? const DirUsage(0, 0) : await measureDirUsage(dir);

    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Удалить папку «$entry»?'),
        content: Text(
          'Будет удалено: ${usage.files} файлов, ${formatBytes(usage.bytes)}.\n'
          '${network ? 'Удаляются только скачанные копии на телефоне — на сервере (SMB) ничего не удаляется.\n' : ''}'
          'Действие необратимо.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            child: const Text('Удалить навсегда'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      if (network) {
        final parsed = parseNetworkPath(entry);
        if (parsed != null) {
          await _syncService.deleteLocalRoot(parsed.$1, parsed.$2);
        }
      } else {
        await _localFolders.deleteFolder(entry);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось удалить файлы: $e')),
      );
      return;
    }

    if (!mounted) return;
    setState(() {
      _folders.removeAt(index);
      _selectedIndex = null;
    });
    _saveFolders();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Папка «$entry» удалена'
          '${usage.bytes > 0 ? ', освобождено ${formatBytes(usage.bytes)}' : ''}',
        ),
      ),
    );
  }

  // ── Match folders with network shares ────────────────────

  /// The name a folder entry is matched by: for a network path
  /// (`\\host\share`) the share name, otherwise the entry itself.
  String _folderDisplayName(String entry) {
    if (!entry.startsWith('\\\\')) return entry;
    final parts = entry.split('\\');
    return parts.isEmpty ? entry : parts.last;
  }

  void _matchShareWithFolder(int deviceIndex, String shareName) {
    final device = _foundDevices[deviceIndex];
    final networkPath = '\\\\${device.ip}\\$shareName';

    // Already linked to this exact path: nothing to do.
    if (_folders.contains(networkPath)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Уже добавлено: $networkPath'),
          backgroundColor: Theme.of(context).colorScheme.tertiary,
        ),
      );
      return;
    }

    // Match against a folder whose display name equals the share name.
    for (int i = 0; i < _folders.length; i++) {
      if (_folderDisplayName(_folders[i]).toLowerCase() ==
          shareName.toLowerCase()) {
        setState(() {
          _folders[i] = networkPath;
        });
        _saveFolders();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Связано: "$shareName" → $networkPath'),
            backgroundColor: Theme.of(context).colorScheme.primary,
          ),
        );
        return;
      }
    }

    // No match found — offer to add as a new folder.
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Папка не найдена'),
        content: Text(
          'Шара "$shareName" не найдена в списке папок.\n'
          'Добавить как новую папку?\n\nПуть: $networkPath',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          ElevatedButton(
            onPressed: () {
              setState(() {
                _folders.add(networkPath);
              });
              _saveFolders();
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Добавлено: $networkPath'),
                  backgroundColor: Theme.of(context).colorScheme.primary,
                ),
              );
            },
            child: const Text('Добавить'),
          ),
        ],
      ),
    );
  }


  // ── Sync / open linked folders ───────────────────────────

  Future<void> _syncFolder(String entry) async {
    final parsed = parseNetworkPath(entry);
    if (parsed == null || _syncing.contains(entry)) return;
    final (host, share) = parsed;

    setState(() {
      _syncing.add(entry);
      _syncStatus[entry] = 'Синхронизация...';
    });

    try {
      final result = await _syncService.syncShare(
        host: host,
        share: share,
        user: _smbUserController.text.isEmpty
            ? null
            : _smbUserController.text,
        password: _smbPassController.text.isEmpty
            ? null
            : _smbPassController.text,
        onProgress: (progress) {
          if (!mounted) return;
          setState(() {
            _syncStatus[entry] =
                'Синхронизация ${progress.current}/${progress.total}: '
                '${progress.name}';
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _syncStatus[entry] = 'Готово: $result';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _syncStatus[entry] = 'Ошибка синхронизации: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _syncing.remove(entry);
        });
      }
    }
  }

  void _openFolder(String entry) {
    if (isNetworkPath(entry)) {
      final parsed = parseNetworkPath(entry);
      if (parsed == null) return;
      final (host, share) = parsed;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => FolderBrowserPage(
            title: '\\\\$host\\$share',
            loadRoot: () => _syncService.localRoot(host, share),
          ),
        ),
      );
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FolderBrowserPage(
          title: entry,
          loadRoot: () => _localFolders.ensureFolder(entry),
        ),
      ),
    );
  }

  // ── Incoming files from other apps (Share) ───────────────

  Future<void> _handleInitialShare() async {
    try {
      final files = await _shareIntent.getInitial();
      if (files.isNotEmpty) {
        await _onIncomingFiles(files);
        return;
      }
      final text = await _shareIntent.getInitialText();
      if (text != null) await _onIncomingText(text);
    } catch (_) {
      // No share, or the plugin is unavailable (e.g. in tests).
      return;
    }
  }

  Future<void> _onIncomingFiles(List<IncomingFile> files) async {
    if (files.isEmpty || !mounted) return;

    final target = await _pickLocalFolder();
    if (target == null) {
      await _shareIntent.reset();
      return;
    }

    final dir = await _localFolders.ensureFolder(target);
    var saved = 0;
    for (final file in files) {
      try {
        final source = File(file.path);
        if (!await source.exists()) continue;
        final suggested =
            LocalFoldersService.suggestName(file.name, file.mimeType);
        final name = LocalFoldersService.uniqueFileName(dir, suggested);
        await source.copy('${dir.path}/$name');
        saved++;
      } catch (_) {
        // Skip a file we cannot copy.
        continue;
      }
    }

    await _shareIntent.reset();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Сохранено файлов: $saved в «$target»')),
    );
  }

  /// Handles a shared text/URL: offers to save the file (if there is one) or
  /// the link itself into a chosen local folder.
  Future<void> _onIncomingText(String text) async {
    if (!mounted) return;
    final url = UrlShareService.extractFirstUrl(text);
    if (url == null) {
      await _shareIntent.reset();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('В поделённом тексте нет ссылки')),
      );
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Проверяю ссылку…'),
        duration: Duration(seconds: 15),
      ),
    );
    final info = await _urlShare.inspect(url);
    if (!mounted) return;
    messenger.hideCurrentSnackBar();

    final action = await _askLinkAction(info);
    if (action == null) {
      await _shareIntent.reset();
      return;
    }
    if (!mounted) return;

    final suggested = UrlShareService.suggestedFileName(
      info,
      asLink: action == _LinkAction.saveLink,
    );
    final fileName = await _askFileName(suggested);
    if (fileName == null) {
      await _shareIntent.reset();
      return;
    }
    if (!mounted) return;

    final target = await _pickLocalFolder();
    if (target == null) {
      await _shareIntent.reset();
      return;
    }

    try {
      final dir = await _localFolders.ensureFolder(target);
      final File saved = action == _LinkAction.saveFile
          ? await _urlShare.downloadFile(info, dir, desiredName: fileName)
          : await _urlShare.saveLink(info, dir, desiredName: fileName);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Сохранено: ${_fileNameOf(saved.path)} в «$target»'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось сохранить: $e')),
      );
    } finally {
      await _shareIntent.reset();
    }
  }

  /// Asks what to save for an inspected link. Returns null when cancelled.
  Future<_LinkAction?> _askLinkAction(SharedLinkInfo info) {
    return showDialog<_LinkAction>(
      context: context,
      builder: (ctx) {
        final actions = <Widget>[];
        late final String message;

        void add(String label, _LinkAction action, {bool primary = false}) {
          actions.add(
            primary
                ? ElevatedButton(
                    onPressed: () => Navigator.pop(ctx, action),
                    child: Text(label),
                  )
                : TextButton(
                    onPressed: () => Navigator.pop(ctx, action),
                    child: Text(label),
                  ),
          );
        }

        if (info.kind == SharedLinkKind.file) {
          final name = info.fileName ??
              UrlShareService.fileNameFromUri(info.uri) ??
              info.uri.host;
          message = 'Найден файл: $name\n\nЧто сохранить?';
          add('Сохранить ссылку', _LinkAction.saveLink);
          add('Сохранить файл', _LinkAction.saveFile, primary: true);
        } else if (info.kind == SharedLinkKind.page) {
          message = 'По ссылке открывается веб-страница, а не файл.\n'
              'Можно сохранить только ссылку.';
          add('Сохранить ссылку', _LinkAction.saveLink, primary: true);
        } else if (info.kind == SharedLinkKind.unavailable) {
          message = 'Не удалось получить файл (нужен вход или ошибка).\n'
              'Сохранить только ссылку?';
          add('Сохранить ссылку', _LinkAction.saveLink, primary: true);
        } else {
          message = 'Не удалось точно определить, что лежит по ссылке.';
          add('Сохранить ссылку', _LinkAction.saveLink);
          add('Попробовать скачать файл', _LinkAction.saveFile, primary: true);
        }

        actions.add(
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
        );

        return AlertDialog(
          title: const Text('Поделились ссылкой'),
          content: Text(message),
          actions: actions,
        );
      },
    );
  }

  /// Prompts for a file name, prefilled with [suggested]. Null when cancelled.
  Future<String?> _askFileName(String suggested) async {
    final controller = TextEditingController(text: suggested);
    try {
      final raw = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Сохранить как'),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              labelText: 'Имя файла',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Отмена'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, controller.text),
              child: const Text('Сохранить'),
            ),
          ],
        ),
      );
      final trimmed = (raw ?? '').trim();
      return trimmed.isEmpty ? null : trimmed;
    } finally {
      controller.dispose();
    }
  }

  /// The file name component of [path].
  String _fileNameOf(String path) {
    final slash = path.lastIndexOf(RegExp(r'[/\\]'));
    return slash < 0 ? path : path.substring(slash + 1);
  }

  /// Asks the user to choose (or create) a local folder. Returns its name.
  Future<String?> _pickLocalFolder() {
    final locals = _folders.where((f) => !isNetworkPath(f)).toList();

    return showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Куда сохранить файл?'),
        children: [
          for (final name in locals)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, name),
              child: Row(
                children: [
                  const Icon(Icons.folder),
                  const SizedBox(width: 8),
                  Expanded(child: Text(name)),
                ],
              ),
            ),
          const Divider(height: 1),
          SimpleDialogOption(
            onPressed: () async {
              final created = await _promptNewFolder(ctx);
              if (created != null && ctx.mounted) {
                Navigator.pop(ctx, created);
              }
            },
            child: const Row(
              children: [
                Icon(Icons.create_new_folder),
                SizedBox(width: 8),
                Text('Создать новую'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<String?> _promptNewFolder(BuildContext parentCtx) async {
    final controller = TextEditingController();
    final raw = await showDialog<String>(
      context: parentCtx,
      builder: (ctx) => AlertDialog(
        title: const Text('Новая папка'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            labelText: 'Имя папки',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Создать'),
          ),
        ],
      ),
    );

    final trimmed = (raw ?? '').trim();
    if (trimmed.isEmpty) return null;
    final name = LocalFoldersService.sanitizeFolderName(trimmed);

    try {
      await _localFolders.ensureFolder(name);
    } catch (_) {
      return null;
    }

    if (!_folders.any(
      (f) => !isNetworkPath(f) && f.toLowerCase() == name.toLowerCase(),
    )) {
      if (!mounted) return name;
      setState(() {
        _folders.add(name);
      });
      _saveFolders();
    }
    return name;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('DataPocket'),
      ),
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              // ── IP display ──
              Text(
                _ipLabel,
                style: const TextStyle(fontSize: 16),
                textAlign: TextAlign.center,
              ),
              const Divider(height: 30),

              // ── Add folder ──
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _folderController,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        labelText: 'Имя папки',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  ElevatedButton(
                    onPressed: _addFolder,
                    child: const Text('Добавить'),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // ── SMB credentials ──
              TextField(
                controller: _smbUserController,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: 'Имя пользователя (SMB)',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _smbPassController,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: 'Пароль (SMB) — не сохраняется',
                ),
                obscureText: true,
              ),
              const SizedBox(height: 10),

              // ── Scan network button ──
              ElevatedButton.icon(
                onPressed: _isScanning ? null : _scanNetwork,
                icon: _isScanning
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.wifi_find),
                label: Text(_isScanning ? 'Сканирование...' : 'Найти в сети'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  foregroundColor: Theme.of(context).colorScheme.onPrimary,
                ),
              ),
              if (_scanStatus.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Text(
                    _scanStatus,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              const SizedBox(height: 10),


              // ── Folders list ──
              if (_folders.isEmpty)
                Text('Список папок пуст',
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant))
              else
                Container(
                  constraints: const BoxConstraints(maxHeight: 200),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: _folders.length,
                    itemBuilder: (context, index) {
                      final isSelected = index == _selectedIndex;
                      final isNetworkPath =
                          _folders[index].startsWith('\\\\');
                      final entry = _folders[index];
                      final status = _syncStatus[entry];
                      final syncing = _syncing.contains(entry);
                      return ListTile(
                        title: Text(
                          entry,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: isNetworkPath
                            ? Text(
                                status ?? 'Сетевой путь',
                                style: const TextStyle(fontSize: 10),
                              )
                            : null,
                        trailing: isNetworkPath
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (syncing)
                                    const Padding(
                                      padding: EdgeInsets.all(8),
                                      child: SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2),
                                      ),
                                    )
                                  else
                                    IconButton(
                                      icon: const Icon(Icons.sync),
                                      tooltip: 'Синхронизировать',
                                      onPressed: () => _syncFolder(entry),
                                    ),
                                  IconButton(
                                    icon: const Icon(Icons.folder_open),
                                    tooltip: 'Открыть',
                                    onPressed: () => _openFolder(entry),
                                  ),
                                ],
                              )
                            : IconButton(
                                icon: const Icon(Icons.folder_open),
                                tooltip: 'Открыть',
                                onPressed: () => _openFolder(entry),
                              ),
                        selected: isSelected,
                        selectedTileColor: Theme.of(context)
                            .colorScheme
                            .primary
                            .withValues(alpha: 0.12),
                        onTap: () {
                          setState(() {
                            _selectedIndex = index;
                          });
                        },
                      );
                    },
                  ),
                ),
              const SizedBox(height: 10),
              if (_selectedIndex != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      ElevatedButton(
                        onPressed: _deleteSelected,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Theme.of(context).colorScheme.error,
                          foregroundColor:
                              Theme.of(context).colorScheme.onError,
                        ),
                        child: const Text('Удалить папку'),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 10),

              // ── Found devices list (after scan) ──
              if (_foundDevices.isNotEmpty) ...[
                const Divider(height: 20),
                const Text('Найденные устройства',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                Container(
                  constraints: const BoxConstraints(maxHeight: 250),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: _foundDevices.length,
                    itemBuilder: (context, deviceIndex) {
                      final device = _foundDevices[deviceIndex];
                      final isExpanded = _expandedDevices.contains(device.ip);
                      return Column(
                        children: [
                          ListTile(
                            title: Text(device.ip),
                            subtitle: device.shares.isNotEmpty
                                ? Text('${device.shares.length} шар')
                                : const Text('Нет шар'),
                            trailing: Icon(
                              isExpanded
                                  ? Icons.expand_less
                                  : Icons.expand_more,
                            ),
                            onTap: () => _toggleDeviceExpansion(device.ip),
                          ),
                          if (isExpanded)
                            ...device.shares.map((share) {
                              return Padding(
                                padding: const EdgeInsets.only(
                                    left: 48, top: 4, bottom: 4),
                                child: Row(
                                  children: [
                                    const Icon(Icons.folder, size: 16),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(share),
                                    ),
                                    const SizedBox(width: 8),
                                    IconButton(
                                      icon: const Icon(Icons.link, size: 16),
                                      onPressed: () => _matchShareWithFolder(
                                          deviceIndex, share),
                                    ),
                                  ],
                                ),
                              );
                            }),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

