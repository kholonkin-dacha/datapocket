/// A network host that answered on the SMB port during a subnet scan.
class NetworkDevice {
  /// Host address, e.g. `192.168.1.42`.
  final String ip;

  /// The port the host was found on.
  final int port;

  /// Names of the disk shares found on this device (filled after a scan).
  List<String> shares;

  NetworkDevice({
    required this.ip,
    required this.port,
    this.shares = const [],
  });
}
