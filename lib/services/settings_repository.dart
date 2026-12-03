import 'package:shared_preferences/shared_preferences.dart';

/// Persists the user's folder list and SMB user name via
/// [SharedPreferences].
///
/// The folder list and user name are not sensitive and are stored in plain
/// text. The SMB password is deliberately **never** persisted: it is entered
/// on each launch and kept only in memory.
class SettingsRepository {
  static const String _foldersKey = 'folder_list';
  static const String _smbUserKey = 'smb_user';

  /// Key used by older versions to store the SMB password in plain text. It is
  /// only referenced to wipe any value left on the device; passwords are no
  /// longer persisted.
  static const String _legacySmbPassKey = 'smb_pass';

  /// Loads the saved folder list, or an empty list when nothing is stored.
  Future<List<String>> loadFolders() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(_foldersKey) ?? <String>[];
  }

  /// Saves [folders], replacing the previous list.
  Future<void> saveFolders(List<String> folders) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_foldersKey, folders);
  }

  /// Loads the saved SMB user name. The password is never persisted, so it is
  /// not returned here; any password left by an older version is wiped.
  Future<String> loadSmbUser() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(_legacySmbPassKey)) {
      await prefs.remove(_legacySmbPassKey);
    }
    return prefs.getString(_smbUserKey) ?? '';
  }

  /// Saves the SMB user name. The password is intentionally not stored.
  Future<void> saveSmbUser(String user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_smbUserKey, user);
  }
}
