import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:datapocket/utils/dir_usage.dart';

void main() {
  group('formatBytes', () {
    test('formats the expected units', () {
      expect(formatBytes(0), '0 Б');
      expect(formatBytes(512), '512 Б');
      expect(formatBytes(1024), '1.0 КБ');
      expect(formatBytes(1536), '1.5 КБ');
      expect(formatBytes(1024 * 1024), '1.0 МБ');
      expect(formatBytes(1024 * 1024 * 1024), '1.00 ГБ');
    });
  });

  group('measureDirUsage', () {
    test('counts files and sums their bytes', () async {
      final dir = await Directory.systemTemp.createTemp('dp_usage_test');
      try {
        await Directory('${dir.path}/sub').create();
        File('${dir.path}/a.txt').writeAsStringSync('hello');
        File('${dir.path}/sub/b.txt').writeAsStringSync('world!');

        final usage = await measureDirUsage(dir);
        expect(usage.files, 2);
        expect(usage.bytes, 11);
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('a missing directory yields zero', () async {
      final missing =
          Directory('${Directory.systemTemp.path}/dp_missing_${DateTime.now().microsecondsSinceEpoch}');
      final usage = await measureDirUsage(missing);
      expect(usage.files, 0);
      expect(usage.bytes, 0);
    });
  });
}
