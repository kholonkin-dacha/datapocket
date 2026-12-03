import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:permission_handler/permission_handler.dart';

/// Runtime permissions and connectivity checks needed before scanning the
/// local network.
class PermissionsService {
  /// Requests the permissions required to reach the local network.
  ///
  /// Returns `true` when the scan may proceed. On Android versions where a
  /// permission does not apply the request resolves to denied without
  /// blocking, so only a permanent denial or a restriction blocks the scan.
  Future<bool> ensureLocalNetworkAccess() async {
    final statuses = await <Permission>[
      Permission.nearbyWifiDevices,
      Permission.accessLocalNetwork,
    ].request();

    return !statuses.values.any(
      (status) =>
          status == PermissionStatus.permanentlyDenied ||
          status == PermissionStatus.restricted,
    );
  }

  /// Whether the device currently has any network connection.
  Future<bool> hasConnection() async {
    final results = await Connectivity().checkConnectivity();
    return results.any((result) => result != ConnectivityResult.none);
  }

  /// Opens the app's settings page so a permanently denied permission can be
  /// granted by hand.
  Future<void> openSettings() => openAppSettings();
}
