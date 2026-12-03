import 'dart:io';
import 'dart:math' as math;

import 'package:dart_smb2/dart_smb2.dart';
import 'package:flutter/foundation.dart';

import '../models/network_device.dart';

/// Discovers SMB hosts on the local subnet and lists their disk shares.
class NetworkScanner {
  /// The SMB port probed during a scan.
  static const int smbPort = 445;

  /// Timeout for a single host probe.
  static const Duration scanTimeout = Duration(milliseconds: 500);

  /// How many hosts are probed in parallel.
  static const int batchSize = 25;

  /// Highest host number probed in a /24 subnet (1..254).
  static const int maxHosts = 254;

  /// Builds the host addresses (`x.x.x.1` .. `x.x.x.254`) of the /24 subnet
  /// that [wifiIp] belongs to.
  ///
  /// Returns an empty list for a missing or invalid address.
  List<String> generateSubnetIps(String? wifiIp) {
    if (wifiIp == null || wifiIp == 'null') return const [];
    final parts = wifiIp.split('.');
    if (parts.length != 4) return const [];
    final prefix = '${parts[0]}.${parts[1]}.${parts[2]}.';
    return [for (int i = 1; i <= maxHosts; i++) '$prefix$i'];
  }

  /// Probes every address in [ips] on [smbPort] in parallel and returns the
  /// ones that accept a connection.
  Future<List<String>> scanBatch(List<String> ips) async {
    final futures = ips.map((ip) async {
      try {
        final socket = await Socket.connect(ip, smbPort, timeout: scanTimeout);
        socket.close();
        return ip;
      } catch (_) {
        return null;
      }
    });
    final results = await Future.wait(futures);
    return results.whereType<String>().toList();
  }

  /// Scans the subnet of [wifiIp] in batches.
  ///
  /// [onProgress] is called with the number of hosts checked so far and the
  /// total, [onBatch] with the devices found so far after each batch, so the
  /// UI can update incrementally.
  Future<List<NetworkDevice>> scanSubnet(
    String? wifiIp, {
    void Function(int scanned, int total)? onProgress,
    void Function(List<NetworkDevice> devices)? onBatch,
  }) async {
    final ips = generateSubnetIps(wifiIp);
    final found = <NetworkDevice>[];
    var scanned = 0;

    for (var start = 0; start < ips.length; start += batchSize) {
      final end = math.min(start + batchSize, ips.length);
      final batch = ips.sublist(start, end);
      scanned += batch.length;
      onProgress?.call(scanned, ips.length);

      final batchFound = await scanBatch(batch);
      for (final ip in batchFound) {
        found.add(NetworkDevice(ip: ip, port: smbPort));
      }
      onBatch?.call(List<NetworkDevice>.of(found));
    }
    return found;
  }

  /// Fills [NetworkDevice.shares] for every device in parallel.
  ///
  /// A device that fails (bad credentials, no access, timeout) is left with
  /// an empty share list instead of failing the whole batch.
  Future<void> listSharesBatch(
    List<NetworkDevice> devices, {
    String? user,
    String? password,
  }) async {
    final futures = devices.map((device) async {
      try {
        final shares = await Smb2Pool.listSharesOn(
          host: device.ip,
          user: user,
          password: password,
        );
        device.shares = shares
            .where((s) => s.isDisk && !s.isHidden)
            .map((s) => s.name)
            .toList();
      } catch (e) {
        debugPrint('Error listing shares on ${device.ip}: $e');
        device.shares = [];
      }
    });
    await Future.wait(futures);
  }
}
