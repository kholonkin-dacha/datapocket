import '../utils/dir_usage.dart' as dir_usage;
import 'app_language.dart';

/// Every user-facing string of the app, in Russian and English.
///
/// One instance per language is created once ([ru], [en]); look one up through
/// `context.strings` (see `app_language_scope.dart`). Parameterised texts are
/// methods so that a screen never has to concatenate translated fragments
/// itself.
class AppStrings {
  final AppLanguage language;

  const AppStrings(this.language);

  static const AppStrings ru = AppStrings(AppLanguage.ru);
  static const AppStrings en = AppStrings(AppLanguage.en);

  /// The strings for [language].
  static AppStrings ofLanguage(AppLanguage language) =>
      language == AppLanguage.en ? en : ru;

  /// Whether the current language is Russian.
  bool get isRu => language == AppLanguage.ru;

  /// Picks the Russian ([ru]) or the English ([en]) variant.
  String _t(String ru, String en) => isRu ? ru : en;

  // ── Common ───────────────────────────────────────────────

  String get cancel => _t('Отмена', 'Cancel');
  String get add => _t('Добавить', 'Add');
  String get create => _t('Создать', 'Create');
  String get save => _t('Сохранить', 'Save');
  String get open => _t('Открыть', 'Open');
  String get rename => _t('Переименовать', 'Rename');
  String get delete => _t('Удалить', 'Delete');
  String get back => _t('Назад', 'Back');
  String get up => _t('Вверх', 'Up');

  // ── Interface language switch ────────────────────────────

  String get languageRu => _t('Русский', 'Russian');
  String get languageEn => _t('Английский', 'English');

  // ── Home: device IP ──────────────────────────────────────

  String get ipSearching => _t('Ищу...', 'Searching…');
  String get ipNotFound => _t(
    'Wi-Fi IP не найден (телефон не в Wi-Fi?)',
    'Wi-Fi IP not found (is the phone on Wi-Fi?)',
  );
  String ipError(Object error) => _t('Ошибка: $error', 'Error: $error');

  // ── Home: inputs and scan button ─────────────────────────

  String get folderName => _t('Имя папки', 'Folder name');
  String get smbUser => _t('Имя пользователя (SMB)', 'User name (SMB)');
  String get smbPassword =>
      _t('Пароль (SMB) — не сохраняется', 'Password (SMB) — not saved');
  String get scanNetwork => _t('Найти в сети', 'Scan network');
  String get scanning => _t('Сканирование...', 'Scanning…');

  // ── Home: scan status ────────────────────────────────────

  String get noLocalNetworkAccess => _t(
    'Нет доступа к локальной сети. Разрешите его в настройках.',
    'No access to the local network. Allow it in the settings.',
  );
  String get noConnection =>
      _t('Нет подключения к сети', 'No network connection');
  String get ipUndetermined => _t(
    'Не удалось определить IP. Проверьте подключение к Wi-Fi',
    'Could not determine the IP. Check the Wi-Fi connection',
  );
  String scanProgress(int scanned, int total, int percent) => _t(
    'Проверка $scanned/$total IP ($percent%)',
    'Checking $scanned/$total IP ($percent%)',
  );
  String fetchingShares(int devices) => _t(
    'Получение списка шар ($devices устройств)...',
    'Fetching the share list ($devices devices)…',
  );
  String scanFoundDevices(int devices) => _t(
    'Найдено устройств: $devices. '
        'Нажмите на устройство для просмотра шар.',
    'Devices found: $devices. Tap a device to see its shares.',
  );
  String get noDevicesFound => _t('Устройства не найдены', 'No devices found');
  String scanError(Object error) =>
      _t('Ошибка сканирования: $error', 'Scan error: $error');

  // ── Home: folders ────────────────────────────────────────

  String get foldersEmpty =>
      _t('Список папок пуст', 'The folder list is empty');
  String get foldersTitle => _t('Папки', 'Folders');
  String get foldersEmptyHint => _t(
    'Добавьте папку выше или найдите шары в сети',
    'Add a folder above or scan the network for shares',
  );
  String get networkPath => _t('Сетевой путь', 'Network path');
  String get syncTooltip => _t('Синхронизировать', 'Synchronize');
  String get deleteFolder => _t('Удалить папку', 'Delete folder');
  String folderAlreadyExists(String name) =>
      _t('Папка "$name" уже есть', 'The folder "$name" already exists');
  String folderCreateFailed(Object error) => _t(
    'Не удалось создать папку: $error',
    'Could not create the folder: $error',
  );
  String deleteFolderTitle(String entry) =>
      _t('Удалить папку «$entry»?', 'Delete the folder "$entry"?');
  String get deleteForever => _t('Удалить навсегда', 'Delete permanently');
  String deleteFolderBody({
    required int files,
    required String size,
    required bool network,
  }) {
    final body = StringBuffer(
      _t(
        'Будет удалено: $files файлов, $size.\n',
        'Will be deleted: $files files, $size.\n',
      ),
    );
    if (network) {
      body.write(
        _t(
          'Удаляются только скачанные копии на телефоне — '
              'на сервере (SMB) ничего не удаляется.\n',
          'Only the downloaded copies on the phone are deleted — '
              'nothing is removed from the server (SMB).\n',
        ),
      );
    }
    body.write(_t('Действие необратимо.', 'This action cannot be undone.'));
    return body.toString();
  }

  String folderDeleteFailed(Object error) => _t(
    'Не удалось удалить файлы: $error',
    'Could not delete the files: $error',
  );
  String folderDeleted(String entry, {String? freed}) => _t(
    'Папка «$entry» удалена${freed == null ? '' : ', освобождено $freed'}',
    'The folder "$entry" was deleted'
        '${freed == null ? '' : ', $freed freed'}',
  );

  // ── Home: matching shares with folders ───────────────────

  String alreadyAdded(String path) =>
      _t('Уже добавлено: $path', 'Already added: $path');
  String linked(String share, String path) =>
      _t('Связано: "$share" → $path', 'Linked: "$share" → $path');
  String get shareFolderNotFound => _t('Папка не найдена', 'Folder not found');
  String shareNotFoundBody(String share, String path) => _t(
    'Шара "$share" не найдена в списке папок.\n'
        'Добавить как новую папку?\n\nПуть: $path',
    'The share "$share" is not in the folder list.\n'
        'Add it as a new folder?\n\nPath: $path',
  );
  String added(String path) => _t('Добавлено: $path', 'Added: $path');

  // ── Home: sync ───────────────────────────────────────────

  String get syncing => _t('Синхронизация...', 'Syncing…');
  String syncProgress(int current, int total, String name) => _t(
    'Синхронизация $current/$total: $name',
    'Syncing $current/$total: $name',
  );
  String syncDone(String summary) => _t('Готово: $summary', 'Done: $summary');
  String syncError(Object error) =>
      _t('Ошибка синхронизации: $error', 'Sync error: $error');
  String syncSummary({
    required int downloaded,
    required int skipped,
    required int deleted,
    required int errors,
  }) => _t(
    'скачано $downloaded, пропущено $skipped, удалено $deleted, '
        'ошибок $errors',
    'downloaded $downloaded, skipped $skipped, deleted $deleted, '
        'errors $errors',
  );

  // ── Home: found devices ──────────────────────────────────

  String get foundDevices => _t('Найденные устройства', 'Found devices');
  String sharesCount(int count) =>
      _t('$count шар', count == 1 ? '$count share' : '$count shares');
  String get noShares => _t('Нет шар', 'No shares');

  // ── Home: incoming shared files and links ────────────────

  String shareSavedCount(int count, String folder) => _t(
    'Сохранено файлов: $count в «$folder»',
    'Files saved: $count to "$folder"',
  );
  String get noLinkInSharedText =>
      _t('В поделённом тексте нет ссылки', 'The shared text has no link');
  String get checkingLink => _t('Проверяю ссылку…', 'Checking the link…');
  String savedAs(String name, String folder) =>
      _t('Сохранено: $name в «$folder»', 'Saved: $name to "$folder"');
  String saveFailed(Object error) =>
      _t('Не удалось сохранить: $error', 'Could not save: $error');
  String get sharedLinkTitle => _t('Поделились ссылкой', 'Shared link');
  String foundFile(String name) => _t(
    'Найден файл: $name\n\nЧто сохранить?',
    'File found: $name\n\nWhat should be saved?',
  );
  String get saveLink => _t('Сохранить ссылку', 'Save link');
  String get saveFile => _t('Сохранить файл', 'Save file');
  String get pageNotAFile => _t(
    'По ссылке открывается веб-страница, а не файл.\n'
        'Можно сохранить только ссылку.',
    'The link opens a web page, not a file.\n'
        'Only the link itself can be saved.',
  );
  String get fileUnavailable => _t(
    'Не удалось получить файл (нужен вход или ошибка).\n'
        'Сохранить только ссылку?',
    'Could not fetch the file (a sign-in is required, or an error).\n'
        'Save the link only?',
  );
  String get unknownLink => _t(
    'Не удалось точно определить, что лежит по ссылке.',
    'Could not tell what the link points to.',
  );
  String get tryDownloadFile =>
      _t('Попробовать скачать файл', 'Try downloading the file');
  String get saveAs => _t('Сохранить как', 'Save as');
  String get fileName => _t('Имя файла', 'File name');
  String get whereToSave =>
      _t('Куда сохранить файл?', 'Where to save the file?');
  String get createNew => _t('Создать новую', 'Create a new one');
  String get newFolder => _t('Новая папка', 'New folder');
  String get linkShortcutTitle => _t('Ссылка', 'Link');

  // ── Folder browser ───────────────────────────────────────

  String openFileFailed(Object message) => _t(
    'Не удалось открыть файл: $message',
    'Could not open the file: $message',
  );
  String get newName => _t('Новое имя', 'New name');
  String get fileNameExists => _t(
    'Файл с таким именем уже есть',
    'A file with that name already exists',
  );
  String renameFailed(Object error) =>
      _t('Не удалось переименовать: $error', 'Could not rename: $error');
  String get deleteFileTitle => _t('Удалить файл?', 'Delete the file?');
  String deleteFailed(Object error) =>
      _t('Не удалось удалить: $error', 'Could not delete: $error');
  String get folderIsEmpty => _t('Папка пуста.', 'The folder is empty.');

  // ── Player ───────────────────────────────────────────────

  String get playerTitle => _t('Плеер', 'Player');
  String volumeLabel(int percent) =>
      _t('Громкость: $percent%', 'Volume: $percent%');
  String get volumeUp => _t('Громкость +', 'Volume +');
  String get volumeDown => _t('Громкость −', 'Volume −');
  String get previousTrack => _t('Предыдущий', 'Previous');
  String get nextTrack => _t('Следующий', 'Next');
  String get play => _t('Играть', 'Play');
  String get pause => _t('Пауза', 'Pause');
  String get stop => _t('Стоп', 'Stop');
  String trackOpenFailed(Object error) =>
      _t('Не удалось открыть трек: $error', 'Could not open the track: $error');

  // ── Sizes ────────────────────────────────────────────────

  String get byteUnit => _t('Б', 'B');
  String get kbUnit => _t('КБ', 'KB');
  String get mbUnit => _t('МБ', 'MB');
  String get gbUnit => _t('ГБ', 'GB');

  /// Formats [bytes] with the units of this language.
  String formatBytes(int bytes) => dir_usage.formatBytes(
    bytes,
    byteUnit: byteUnit,
    kbUnit: kbUnit,
    mbUnit: mbUnit,
    gbUnit: gbUnit,
  );
}
