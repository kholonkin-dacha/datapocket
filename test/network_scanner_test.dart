import 'package:flutter_test/flutter_test.dart';

import 'package:datapocket/services/network_scanner.dart';

void main() {
  final scanner = NetworkScanner();

  group('NetworkScanner.generateSubnetIps', () {
    test('returns the 254 hosts of a valid /24 subnet', () {
      final ips = scanner.generateSubnetIps('192.168.1.42');

      expect(ips.length, 254);
      expect(ips.first, '192.168.1.1');
      expect(ips.last, '192.168.1.254');
    });

    test('preserves the first three octets', () {
      final ips = scanner.generateSubnetIps('10.0.5.200');

      expect(ips.every((ip) => ip.startsWith('10.0.5.')), isTrue);
    });

    test('returns empty for missing or invalid input', () {
      expect(scanner.generateSubnetIps(null), isEmpty);
      expect(scanner.generateSubnetIps('null'), isEmpty);
      expect(scanner.generateSubnetIps('192.168.1'), isEmpty);
      expect(scanner.generateSubnetIps('not-an-ip'), isEmpty);
    });
  });
}
