import 'package:flutter_test/flutter_test.dart';

import 'package:datapocket/services/url_share_service.dart';

void main() {
  group('extractFirstUrl', () {
    test('finds a URL inside arbitrary text', () {
      expect(
        UrlShareService.extractFirstUrl('Глянь https://example.com/doc.pdf тут'),
        'https://example.com/doc.pdf',
      );
    });

    test('keeps the query and strips trailing punctuation', () {
      expect(
        UrlShareService.extractFirstUrl('link: https://a.com/b?x=1).'),
        'https://a.com/b?x=1',
      );
    });

    test('returns null when there is no URL', () {
      expect(UrlShareService.extractFirstUrl('просто текст'), isNull);
    });
  });

  group('classify', () {
    test('attachment header means a file', () {
      expect(
        UrlShareService.classify(
          200,
          'application/octet-stream',
          'attachment; filename="a.bin"',
        ),
        SharedLinkKind.file,
      );
    });

    test('html content type means a page', () {
      expect(
        UrlShareService.classify(200, 'text/html; charset=utf-8', null),
        SharedLinkKind.page,
      );
    });

    test('pdf content type means a file', () {
      expect(
        UrlShareService.classify(200, 'application/pdf', null),
        SharedLinkKind.file,
      );
    });

    test('error statuses mean unavailable', () {
      expect(
        UrlShareService.classify(403, 'text/html', null),
        SharedLinkKind.unavailable,
      );
      expect(
        UrlShareService.classify(404, 'application/pdf', null),
        SharedLinkKind.unavailable,
      );
    });

    test('empty content type means unknown', () {
      expect(UrlShareService.classify(200, null, null), SharedLinkKind.unknown);
    });
  });

  group('classify (byte sniffing)', () {
    test('PDF magic bytes win over a misleading content type', () {
      final pdf = <int>[0x25, 0x50, 0x44, 0x46, 0x2D, 0x31];
      expect(
        UrlShareService.classify(200, 'text/html', null, firstBytes: pdf),
        SharedLinkKind.file,
      );
    });

    test('HTML bytes classify as a page', () {
      final html = '<!DOCTYPE html><html><body>hi</body></html>'.codeUnits;
      expect(
        UrlShareService.classify(
          200,
          'application/octet-stream',
          null,
          firstBytes: html,
        ),
        SharedLinkKind.page,
      );
    });

    test('looksLikeFileBytes detects common signatures', () {
      expect(
        UrlShareService.looksLikeFileBytes([0x25, 0x50, 0x44, 0x46]),
        isTrue,
      );
      expect(
        UrlShareService.looksLikeFileBytes([0x50, 0x4B, 0x03, 0x04]),
        isTrue,
      );
      expect(
        UrlShareService.looksLikeFileBytes([0x89, 0x50, 0x4E, 0x47]),
        isTrue,
      );
      expect(UrlShareService.looksLikeFileBytes('<htm'.codeUnits), isFalse);
    });
  });

  group('fileNameFromContentDisposition', () {
    test('reads a quoted filename', () {
      expect(
        UrlShareService.fileNameFromContentDisposition(
          'attachment; filename="report.pdf"',
        ),
        'report.pdf',
      );
    });

    test('reads an unquoted filename', () {
      expect(
        UrlShareService.fileNameFromContentDisposition(
          'attachment; filename=music.mp3',
        ),
        'music.mp3',
      );
    });

    test('decodes an RFC 5987 filename*', () {
      expect(
        UrlShareService.fileNameFromContentDisposition(
          "attachment; filename*=UTF-8''%D0%9E%D1%82%D1%87%D1%91%D1%82.pdf",
        ),
        'Отчёт.pdf',
      );
    });

    test('returns null for a missing header', () {
      expect(UrlShareService.fileNameFromContentDisposition(null), isNull);
    });
  });

  group('fileNameFromUri', () {
    test('uses the last path segment', () {
      expect(
        UrlShareService.fileNameFromUri(
          Uri.parse('https://a.com/dir/doc.pdf'),
        ),
        'doc.pdf',
      );
    });

    test('decodes percent-encoding', () {
      expect(
        UrlShareService.fileNameFromUri(
          Uri.parse('https://a.com/%D0%B4%D0%BE%D0%BA.pdf'),
        ),
        'док.pdf',
      );
    });

    test('returns null when there is no segment', () {
      expect(
        UrlShareService.fileNameFromUri(Uri.parse('https://a.com/')),
        isNull,
      );
    });
  });

  group('extensionForContentType', () {
    test('maps common types', () {
      expect(UrlShareService.extensionForContentType('application/pdf'), 'pdf');
      expect(UrlShareService.extensionForContentType('audio/mpeg'), 'mp3');
      expect(
        UrlShareService.extensionForContentType('text/html; charset=utf-8'),
        'html',
      );
    });

    test('returns null for an unknown type', () {
      expect(
        UrlShareService.extensionForContentType('application/x-weird'),
        isNull,
      );
    });
  });

  group('suggestedFileName', () {
    test('uses the file name from the URL', () {
      final info = SharedLinkInfo(
        uri: Uri.parse('https://a.com/dir/doc.pdf'),
        kind: SharedLinkKind.file,
      );
      expect(UrlShareService.suggestedFileName(info), 'doc.pdf');
    });

    test('adds an extension from the content type', () {
      final info = SharedLinkInfo(
        uri: Uri.parse('https://a.com/dir/doc'),
        kind: SharedLinkKind.file,
        contentType: 'application/pdf',
      );
      expect(UrlShareService.suggestedFileName(info), 'doc.pdf');
    });

    test('a link shortcut gets an .html name', () {
      final info = SharedLinkInfo(
        uri: Uri.parse('https://a.com/dir/doc.pdf'),
        kind: SharedLinkKind.page,
      );
      expect(
        UrlShareService.suggestedFileName(info, asLink: true),
        'doc.html',
      );
    });
  });

  group('linkShortcutHtml', () {
    test('contains an HTML redirect to the url', () {
      final html =
          UrlShareService.linkShortcutHtml('https://example.com/a?b=1&c=2');
      expect(html.contains('http-equiv="refresh"'), isTrue);
      expect(html.contains('url=https://example.com/a?b=1&amp;c=2'), isTrue);
    });
  });
}
