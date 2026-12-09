import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../l10n/app_language_scope.dart';
import '../l10n/app_strings.dart';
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
import '../widgets/language_toggle.dart';
import 'folder_browser_page.dart';

/// The choice made when saving a shared link.
enum _LinkAction { saveFile, saveLink }

/// What the IP label above the folder list currently shows.
enum _IpStatus { searching, found, notFound, error }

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
  ///
  /// Each status is a builder so the text follows the interface language: a
  /// language change re-renders the current status instead of freezing the one
  /// that was active when it was set.
  final Map<String, String Function(AppStrings)> _syncStatus = {};

  /// Folder entries currently being synced.
  final Set<String> _syncing = {};

  final TextEditingController _folderController = TextEditingController();
  final TextEditingController _smbUserController = TextEditingController();
  final TextEditingController _smbPassController = TextEditingController();

  /// Scroll controllers: the page itself and the two framed list zones (their
  /// scrollbars appear only when the content does not fit).
  final ScrollController _pageScroll = ScrollController();
  final ScrollController _foldersScroll = ScrollController();
  final ScrollController _devicesScroll = ScrollController();

  List<String> _folders = [];
  int? _selectedIndex;

  /// The phone's Wi-Fi IP, used both for display and for scanning.
  String? _deviceIp;
  _IpStatus _ipStatus = _IpStatus.searching;
  Object? _ipError;

  // ── Network scanning state ────────────────────────────────
  List<NetworkDevice> _foundDevices = [];
  bool _isScanning = false;

  /// The current scan message, built on demand in the current language.
  String Function(AppStrings strings)? _scanStatus;
  final Set<String> _expandedDevices = {};

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
    _loadFolders();
    _loadSmbUser();
    _refreshIp();

    _shareSub = _shareIntent.stream.listen(_onIncomingFiles, onError: (_) {});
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
    _pageScroll.dispose();
    _foldersScroll.dispose();
    _devicesScroll.dispose();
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
      _ipStatus = _IpStatus.searching;
      _ipError = null;
    });

    try {
      final ip = await NetworkInfo().getWifiIP();
      if (!mounted) return;
      setState(() {
        _deviceIp = (ip == null || ip == 'null') ? null : ip;
        _ipStatus = _deviceIp == null ? _IpStatus.notFound : _IpStatus.found;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _deviceIp = null;
        _ipStatus = _IpStatus.error;
        _ipError = e;
      });
    }
  }

  /// The IP label for the current state, in [strings]' language.
  String _ipLabel(AppStrings strings) => switch (_ipStatus) {
    _IpStatus.searching => strings.ipSearching,
    _IpStatus.found => _deviceIp ?? '',
    _IpStatus.notFound => strings.ipNotFound,
    _IpStatus.error => strings.ipError(_ipError ?? ''),
  };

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
        _scanStatus = (s) => s.noLocalNetworkAccess;
      });
      await _permissions.openSettings();
      return;
    }

    if (!await _permissions.hasConnection()) {
      if (!mounted) return;
      setState(() {
        _scanStatus = (s) => s.noConnection;
      });
      return;
    }

    // Refresh the IP as part of the scan, so no separate button is needed:
    // pressing "Найти в сети" always works with the current IP.
    await _refreshIp();
    if (!mounted) return;
    if (_deviceIp == null) {
      setState(() {
        _scanStatus = (s) => s.ipUndetermined;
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
      _scanStatus = (s) => s.scanning;
    });

    try {
      final devices = await _scanner.scanSubnet(
        _deviceIp,
        onProgress: (scanned, total) {
          if (!mounted) return;
          final progress = _percent(scanned, total);
          setState(() {
            _scanStatus = (s) => s.scanProgress(scanned, total, progress);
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
            _scanStatus = (s) => s.fetchingShares(devices.length);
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
            _scanStatus = (s) => s.scanFoundDevices(devices.length);
          });
        }
      } else if (mounted) {
        setState(() {
          _scanStatus = (s) => s.noDevicesFound;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _scanStatus = (s) => s.scanError(e);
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
    final s = context.strings;
    final raw = _folderController.text.trim();
    if (raw.isEmpty) return;

    final name = LocalFoldersService.sanitizeFolderName(raw);

    // Reject duplicates of an existing local folder (case-insensitive).
    final exists = _folders.any(
      (f) => isNetworkPath(f) == false && f.toLowerCase() == name.toLowerCase(),
    );
    if (exists) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(s.folderAlreadyExists(name))));
      return;
    }

    try {
      await _localFolders.ensureFolder(name);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(s.folderCreateFailed(e))));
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
    final s = context.strings;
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
    final usage = dir == null
        ? const DirUsage(0, 0)
        : await measureDirUsage(dir);

    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.deleteFolderTitle(entry)),
        content: Text(
          s.deleteFolderBody(
            files: usage.files,
            size: s.formatBytes(usage.bytes),
            network: network,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(s.cancel),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            child: Text(s.deleteForever),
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
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(s.folderDeleteFailed(e))));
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
          s.folderDeleted(
            entry,
            freed: usage.bytes > 0 ? s.formatBytes(usage.bytes) : null,
          ),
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
    final s = context.strings;
    final device = _foundDevices[deviceIndex];
    final networkPath = '\\\\${device.ip}\\$shareName';

    // Already linked to this exact path: nothing to do.
    if (_folders.contains(networkPath)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s.alreadyAdded(networkPath)),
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
            content: Text(s.linked(shareName, networkPath)),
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
        title: Text(s.shareFolderNotFound),
        content: Text(s.shareNotFoundBody(shareName, networkPath)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(s.cancel),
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
                  content: Text(s.added(networkPath)),
                  backgroundColor: Theme.of(context).colorScheme.primary,
                ),
              );
            },
            child: Text(s.add),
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
      _syncStatus[entry] = (s) => s.syncing;
    });

    try {
      final result = await _syncService.syncShare(
        host: host,
        share: share,
        user: _smbUserController.text.isEmpty ? null : _smbUserController.text,
        password: _smbPassController.text.isEmpty
            ? null
            : _smbPassController.text,
        onProgress: (progress) {
          if (!mounted) return;
          setState(() {
            _syncStatus[entry] = (s) =>
                s.syncProgress(progress.current, progress.total, progress.name);
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _syncStatus[entry] = (s) => s.syncDone(
          s.syncSummary(
            downloaded: result.downloaded,
            skipped: result.skipped,
            deleted: result.deleted,
            errors: result.errors,
          ),
        );
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _syncStatus[entry] = (s) => s.syncError(e);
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
        final suggested = LocalFoldersService.suggestName(
          file.name,
          file.mimeType,
        );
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
      SnackBar(content: Text(context.strings.shareSavedCount(saved, target))),
    );
  }

  /// Handles a shared text/URL: offers to save the file (if there is one) or
  /// the link itself into a chosen local folder.
  Future<void> _onIncomingText(String text) async {
    if (!mounted) return;
    final s = context.strings;
    final url = UrlShareService.extractFirstUrl(text);
    if (url == null) {
      await _shareIntent.reset();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(s.noLinkInSharedText)));
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(
        content: Text(s.checkingLink),
        duration: const Duration(seconds: 15),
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
          : await _urlShare.saveLink(
              info,
              dir,
              desiredName: fileName,
              htmlTitle: s.linkShortcutTitle,
            );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.savedAs(_fileNameOf(saved.path), target))),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(s.saveFailed(e))));
    } finally {
      await _shareIntent.reset();
    }
  }

  /// Asks what to save for an inspected link. Returns null when cancelled.
  Future<_LinkAction?> _askLinkAction(SharedLinkInfo info) {
    final s = context.strings;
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
          final name =
              info.fileName ??
              UrlShareService.fileNameFromUri(info.uri) ??
              info.uri.host;
          message = s.foundFile(name);
          add(s.saveLink, _LinkAction.saveLink);
          add(s.saveFile, _LinkAction.saveFile, primary: true);
        } else if (info.kind == SharedLinkKind.page) {
          message = s.pageNotAFile;
          add(s.saveLink, _LinkAction.saveLink, primary: true);
        } else if (info.kind == SharedLinkKind.unavailable) {
          message = s.fileUnavailable;
          add(s.saveLink, _LinkAction.saveLink, primary: true);
        } else {
          message = s.unknownLink;
          add(s.saveLink, _LinkAction.saveLink);
          add(s.tryDownloadFile, _LinkAction.saveFile, primary: true);
        }

        actions.add(
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(s.cancel),
          ),
        );

        return AlertDialog(
          title: Text(s.sharedLinkTitle),
          content: Text(message),
          actions: actions,
        );
      },
    );
  }

  /// Prompts for a file name, prefilled with [suggested]. Null when cancelled.
  Future<String?> _askFileName(String suggested) async {
    final s = context.strings;
    final controller = TextEditingController(text: suggested);
    try {
      final raw = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(s.saveAs),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: s.fileName,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(s.cancel),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, controller.text),
              child: Text(s.save),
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
    final s = context.strings;
    final locals = _folders.where((f) => !isNetworkPath(f)).toList();

    return showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(s.whereToSave),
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
            child: Row(
              children: [
                const Icon(Icons.create_new_folder),
                const SizedBox(width: 8),
                Text(s.createNew),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<String?> _promptNewFolder(BuildContext parentCtx) async {
    final s = context.strings;
    final controller = TextEditingController();
    final raw = await showDialog<String>(
      context: parentCtx,
      builder: (ctx) => AlertDialog(
        title: Text(s.newFolder),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            labelText: s.folderName,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(s.cancel),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: Text(s.create),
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
    final s = context.strings;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Setlist Player'),
        actions: const [LanguageToggle()],
      ),
      body: _OverflowScrollbar(
        controller: _pageScroll,
        child: SingleChildScrollView(
          controller: _pageScroll,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                // ── IP display ──
                Text(
                  _ipLabel(s),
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
                        decoration: InputDecoration(
                          border: const OutlineInputBorder(),
                          labelText: s.folderName,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    ElevatedButton(onPressed: _addFolder, child: Text(s.add)),
                  ],
                ),
                const SizedBox(height: 10),

                // ── SMB credentials ──
                TextField(
                  controller: _smbUserController,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: s.smbUser,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _smbPassController,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    labelText: s.smbPassword,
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
                  label: Text(_isScanning ? s.scanning : s.scanNetwork),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    foregroundColor: Theme.of(context).colorScheme.onPrimary,
                  ),
                ),
                if (_scanStatus != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Text(
                      _scanStatus!(s),
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                const SizedBox(height: 10),

                // ── Folders list ──
                _FramedSection(
                  title: s.foldersTitle,
                  icon: Icons.folder_copy_outlined,
                  count: _folders.length,
                  maxBodyHeight: 240,
                  controller: _foldersScroll,
                  body: _folders.isEmpty
                      ? _EmptyHint(
                          icon: Icons.create_new_folder_outlined,
                          title: s.foldersEmpty,
                          hint: s.foldersEmptyHint,
                        )
                      : ListView.separated(
                          controller: _foldersScroll,
                          shrinkWrap: true,
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          itemCount: _folders.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final isSelected = index == _selectedIndex;
                            final isNetworkPath = _folders[index].startsWith(
                              '\\\\',
                            );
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
                                      status?.call(s) ?? s.networkPath,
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
                                                strokeWidth: 2,
                                              ),
                                            ),
                                          )
                                        else
                                          IconButton(
                                            icon: const Icon(Icons.sync),
                                            tooltip: s.syncTooltip,
                                            onPressed: () => _syncFolder(entry),
                                          ),
                                        IconButton(
                                          icon: const Icon(Icons.folder_open),
                                          tooltip: s.open,
                                          onPressed: () => _openFolder(entry),
                                        ),
                                      ],
                                    )
                                  : IconButton(
                                      icon: const Icon(Icons.folder_open),
                                      tooltip: s.open,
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
                            backgroundColor: Theme.of(context)
                                .colorScheme
                                .error,
                            foregroundColor: Theme.of(context)
                                .colorScheme
                                .onError,
                          ),
                          child: Text(s.deleteFolder),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 10),

                // ── Found devices list (after scan) ──
                if (_foundDevices.isNotEmpty) ...[
                  _FramedSection(
                    title: s.foundDevices,
                    icon: Icons.devices,
                    count: _foundDevices.length,
                    maxBodyHeight: 280,
                    controller: _devicesScroll,
                    body: ListView.builder(
                      controller: _devicesScroll,
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      itemCount: _foundDevices.length,
                      itemBuilder: (context, deviceIndex) {
                        final device = _foundDevices[deviceIndex];
                        final isExpanded = _expandedDevices.contains(device.ip);
                        return Column(
                          children: [
                            ListTile(
                              title: Text(device.ip),
                              subtitle: device.shares.isNotEmpty
                                  ? Text(s.sharesCount(device.shares.length))
                                  : Text(s.noShares),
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
                                    left: 48,
                                    top: 4,
                                    bottom: 4,
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.folder, size: 16),
                                      const SizedBox(width: 8),
                                      Expanded(child: Text(share)),
                                      const SizedBox(width: 8),
                                      IconButton(
                                        icon: const Icon(Icons.link, size: 16),
                                        onPressed: () => _matchShareWithFolder(
                                          deviceIndex,
                                          share,
                                        ),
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
      ),
    );
  }
}

/// A working zone of the home screen: a framed card with a header and a body
/// capped at [maxBodyHeight].
///
/// The frame keeps the zone visible even when it is empty, so it is obvious
/// where folders and found devices live.
class _FramedSection extends StatelessWidget {
  final String title;
  final IconData icon;

  /// Number of items shown in the header badge.
  final int count;

  /// Height at which [body] starts scrolling instead of growing.
  final double maxBodyHeight;

  /// Drives the scrollbar of [body]; must be the scrollable's own controller.
  final ScrollController controller;
  final Widget body;

  const _FramedSection({
    required this.title,
    required this.icon,
    required this.count,
    required this.maxBodyHeight,
    required this.controller,
    required this.body,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    // A Material (not a plain decorated Container) so ListTile inside the body
    // can paint its selection colour and ink splashes.
    return Material(
      color: scheme.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: Row(
              children: [
                Icon(icon, size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                _CountBadge(count: count),
              ],
            ),
          ),
          Divider(height: 1, color: scheme.outlineVariant),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxBodyHeight),
            child: _OverflowScrollbar(controller: controller, child: body),
          ),
        ],
      ),
    );
  }
}

/// A small rounded counter shown in a [_FramedSection] header.
class _CountBadge extends StatelessWidget {
  final int count;

  const _CountBadge({required this.count});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        '$count',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: scheme.primary,
        ),
      ),
    );
  }
}

/// Placeholder shown inside an empty [_FramedSection].
class _EmptyHint extends StatelessWidget {
  final IconData icon;
  final String title;
  final String hint;

  const _EmptyHint({
    required this.icon,
    required this.title,
    required this.hint,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      child: Column(
        children: [
          Icon(icon, size: 28, color: scheme.onSurfaceVariant),
          const SizedBox(height: 8),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 4),
          Text(
            hint,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              color: scheme.onSurfaceVariant.withValues(alpha: 0.85),
            ),
          ),
        ],
      ),
    );
  }
}

/// A scrollbar that is shown only while [controller]'s content overflows.
///
/// An always-on thumb would paint a full-height bar for short lists (which
/// looks broken); hiding it when everything fits would hide the fact that
/// there is more content below. The thumb therefore follows whether the
/// position can actually be scrolled.
class _OverflowScrollbar extends StatelessWidget {
  final ScrollController controller;
  final Widget child;

  const _OverflowScrollbar({required this.controller, required this.child});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final canScroll =
            controller.hasClients && controller.position.maxScrollExtent > 0;
        return Scrollbar(
          controller: controller,
          thumbVisibility: canScroll,
          trackVisibility: canScroll,
          interactive: true,
          thickness: 6,
          radius: const Radius.circular(4),
          child: child,
        );
      },
    );
  }
}
