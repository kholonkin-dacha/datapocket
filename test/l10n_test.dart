// Unit tests for the two-language interface: the language choice, the string
// catalogue and the persistence of the choice.

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:datapocket/l10n/app_language.dart';
import 'package:datapocket/l10n/app_strings.dart';
import 'package:datapocket/services/settings_repository.dart';

/// Representative strings of every screen, used to check that both languages
/// are complete.
final List<String Function(AppStrings)> _samples =
    <String Function(AppStrings)>[
      (s) => s.cancel,
      (s) => s.add,
      (s) => s.create,
      (s) => s.save,
      (s) => s.open,
      (s) => s.rename,
      (s) => s.delete,
      (s) => s.back,
      (s) => s.up,
      (s) => s.languageRu,
      (s) => s.languageEn,
      (s) => s.ipSearching,
      (s) => s.ipNotFound,
      (s) => s.folderName,
      (s) => s.smbUser,
      (s) => s.smbPassword,
      (s) => s.scanNetwork,
      (s) => s.scanning,
      (s) => s.noLocalNetworkAccess,
      (s) => s.noConnection,
      (s) => s.ipUndetermined,
      (s) => s.noDevicesFound,
      (s) => s.foldersEmpty,
      (s) => s.foldersTitle,
      (s) => s.foldersEmptyHint,
      (s) => s.networkPath,
      (s) => s.syncTooltip,
      (s) => s.deleteFolder,
      (s) => s.deleteForever,
      (s) => s.shareFolderNotFound,
      (s) => s.syncing,
      (s) => s.foundDevices,
      (s) => s.noShares,
      (s) => s.noLinkInSharedText,
      (s) => s.checkingLink,
      (s) => s.sharedLinkTitle,
      (s) => s.saveLink,
      (s) => s.saveFile,
      (s) => s.pageNotAFile,
      (s) => s.fileUnavailable,
      (s) => s.unknownLink,
      (s) => s.tryDownloadFile,
      (s) => s.saveAs,
      (s) => s.fileName,
      (s) => s.whereToSave,
      (s) => s.createNew,
      (s) => s.newFolder,
      (s) => s.linkShortcutTitle,
      (s) => s.newName,
      (s) => s.fileNameExists,
      (s) => s.deleteFileTitle,
      (s) => s.folderIsEmpty,
      (s) => s.playerTitle,
      (s) => s.volumeUp,
      (s) => s.volumeDown,
      (s) => s.previousTrack,
      (s) => s.nextTrack,
      (s) => s.play,
      (s) => s.pause,
      (s) => s.stop,
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppLanguage', () {
    test('parses supported codes case-insensitively', () {
      expect(AppLanguage.tryFromCode('EN'), AppLanguage.en);
      expect(AppLanguage.tryFromCode(' ru '), AppLanguage.ru);
      expect(AppLanguage.tryFromCode('uk'), isNull);
      expect(AppLanguage.tryFromCode(null), isNull);
    });

    test('prefers the saved choice, then the device language', () {
      expect(
        AppLanguage.resolve(savedCode: 'ru', deviceLanguageCode: 'en'),
        AppLanguage.ru,
      );
      expect(
        AppLanguage.resolve(savedCode: 'en', deviceLanguageCode: 'ru'),
        AppLanguage.en,
      );
      expect(AppLanguage.resolve(deviceLanguageCode: 'ru'), AppLanguage.ru);
      expect(AppLanguage.resolve(deviceLanguageCode: 'de'), AppLanguage.en);
      expect(AppLanguage.resolve(), AppLanguage.en);
    });
  });

  group('AppStrings', () {
    test('every English string is free of Cyrillic', () {
      for (final sample in _samples) {
        final text = sample(AppStrings.en);
        expect(
          RegExp(r'[А-Яа-яЁё]').hasMatch(text),
          isFalse,
          reason: 'still Russian in EN: "$text"',
        );
      }
    });

    test('every string is translated', () {
      for (final sample in _samples) {
        expect(sample(AppStrings.ru), isNot(sample(AppStrings.en)));
      }
    });

    test('parameterised texts keep their parameters', () {
      expect(AppStrings.ru.scanProgress(3, 254, 1), contains('3/254'));
      expect(AppStrings.en.scanProgress(3, 254, 1), contains('1%)'));
      expect(AppStrings.en.volumeLabel(40), 'Volume: 40%');
      expect(AppStrings.ru.volumeLabel(40), 'Громкость: 40%');
      expect(
        AppStrings.en.syncSummary(
          downloaded: 1,
          skipped: 2,
          deleted: 3,
          errors: 4,
        ),
        contains('downloaded 1'),
      );
      expect(AppStrings.en.deleteFolderTitle('Docs'), contains('Docs'));
      expect(
        AppStrings.en.folderDeleted('Docs', freed: '1.0 KB'),
        contains('1.0 KB'),
      );
      expect(AppStrings.en.shareSavedCount(2, 'Music'), contains('Music'));
      expect(
        AppStrings.en.shareNotFoundBody('Docs', r'\\nas\Docs'),
        contains(r'\\nas\Docs'),
      );
      expect(AppStrings.en.foundFile('a.pdf'), contains('a.pdf'));
    });

    test('formats file sizes with localised units', () {
      expect(AppStrings.ru.formatBytes(1536), '1.5 КБ');
      expect(AppStrings.en.formatBytes(1536), '1.5 KB');
      expect(AppStrings.en.formatBytes(1024 * 1024 * 1024), '1.00 GB');
    });
  });

  group('SettingsRepository', () {
    test('round-trips the interface language code', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});

      final repository = SettingsRepository();
      expect(await repository.loadLanguageCode(), isNull);

      await repository.saveLanguageCode('en');
      expect(await repository.loadLanguageCode(), 'en');
    });
  });
}
