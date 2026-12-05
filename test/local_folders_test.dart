import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:datapocket/services/local_folders_service.dart';

void main() {
  group('sanitizeFolderName', () {
    test('keeps a normal name', () {
      expect(LocalFoldersService.sanitizeFolderName('Photos'), 'Photos');
    });

    test('replaces invalid characters', () {
      expect(
        LocalFoldersService.sanitizeFolderName('  a/b:c*?  '),
        'a_b_c__',
      );
    });

    test('falls back for empty or dot-only names', () {
      expect(LocalFoldersService.sanitizeFolderName('   '), 'folder');
      expect(LocalFoldersService.sanitizeFolderName('..'), 'folder');
    });
  });

  group('uniqueFileName', () {
    test('adds a suffix only when the name already exists', () async {
      final dir = await Directory.systemTemp.createTemp('dp_local_test');
      try {
        File('${dir.path}/a.txt').writeAsStringSync('x');

        expect(LocalFoldersService.uniqueFileName(dir, 'a.txt'), 'a (1).txt');
        expect(LocalFoldersService.uniqueFileName(dir, 'b.txt'), 'b.txt');
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });

  group('suggestName', () {
    final stampPattern = r'^\w+_\d{4}-\d{2}-\d{2}_\d{2}-\d{2}-\d{2}\.\w+$';

    test('keeps a meaningful name', () {
      expect(
        LocalFoldersService.suggestName('Отчёт.pdf', 'application/pdf'),
        'Отчёт.pdf',
      );
    });

    test('adds an extension from the MIME type when missing', () {
      expect(
        LocalFoldersService.suggestName('Отчёт', 'application/pdf'),
        'Отчёт.pdf',
      );
    });

    test('replaces a generated IMG name with a friendly one', () {
      final name = LocalFoldersService.suggestName(
        'IMG_1733345678901.jpg',
        'image/jpeg',
      );
      expect(name, matches(RegExp(stampPattern)));
      expect(name, startsWith('photo_'));
      expect(name, endsWith('.jpg'));
    });

    test('replaces a .null extension using the MIME type', () {
      final name = LocalFoldersService.suggestName(
        'FILE_1733345678901.null',
        'application/pdf',
      );
      expect(name, matches(RegExp(stampPattern)));
      expect(name, endsWith('.pdf'));
    });

    test('handles an empty name', () {
      final name = LocalFoldersService.suggestName('', 'image/png');
      expect(name, startsWith('photo_'));
      expect(name, endsWith('.png'));
    });
  });
}
