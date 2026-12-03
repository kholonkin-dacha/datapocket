import 'package:flutter_test/flutter_test.dart';

import 'package:datapocket/utils/network_path.dart';

void main() {
  group('parseNetworkPath', () {
    test('splits a UNC path into host and share', () {
      final parsed = parseNetworkPath('\\\\192.168.1.10\\Documents');

      expect(parsed, isNotNull);
      expect(parsed!.$1, '192.168.1.10');
      expect(parsed.$2, 'Documents');
    });

    test('keeps share names with spaces', () {
      final parsed = parseNetworkPath('\\\\10.0.0.5\\My Photos');

      expect(parsed!.$1, '10.0.0.5');
      expect(parsed.$2, 'My Photos');
    });

    test('rejects plain names and malformed paths', () {
      expect(parseNetworkPath('Documents'), isNull);
      expect(parseNetworkPath('\\\\'), isNull);
      expect(parseNetworkPath('\\\\host'), isNull);
    });
  });

  group('isNetworkPath', () {
    test('detects UNC paths', () {
      expect(isNetworkPath('\\\\host\\share'), isTrue);
      expect(isNetworkPath('folder'), isFalse);
      expect(isNetworkPath(''), isFalse);
    });
  });
}
