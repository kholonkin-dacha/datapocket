/// Helpers for network share paths, stored in the folder list as
/// `\\host\share` (Windows UNC style).
library;

/// Whether [entry] looks like a network share path (`\\host\share`).
bool isNetworkPath(String entry) => entry.startsWith('\\\\');

/// Splits `\\host\share` into `(host, share)`.
///
/// Returns `null` when [path] is not a valid network share path.
(String host, String share)? parseNetworkPath(String path) {
  if (!isNetworkPath(path)) return null;
  // Drop the two leading backslashes, then split the remainder.
  final parts = path.substring(2).split('\\');
  if (parts.length < 2) return null;
  final host = parts[0].trim();
  final share = parts[1].trim();
  if (host.isEmpty || share.isEmpty) return null;
  return (host, share);
}
