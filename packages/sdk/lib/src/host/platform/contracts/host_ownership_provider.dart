import 'host_ownership_lease.dart';

/// Acquires exclusive host ownership for the trusted operating-system user.
///
/// The platform supplies `ownership_provider`. The caller supplies
/// `run_owned_application`, which settles its work and disposes resources
/// before the lease is released.
///
/// Example:
/// ```dart
/// final lease = await ownership_provider.acquire(); // returns: HostOwnershipLease
/// try {
///   await run_owned_application();
/// } finally {
///   await lease.release();
/// }
/// ```
abstract interface class HostOwnershipProvider {
  /// Returns an acquired [HostOwnershipLease] for the configured user.
  ///
  /// Throws [HostAlreadyOwnedException] without waiting for a competing
  /// instance to exit. The operating system releases ownership at process
  /// termination. Configuration and permission failures propagate separately.
  Future<HostOwnershipLease> acquire();
}

/// Indicates another Rudra host is running for the same operating-system user.
///
/// `ownership_provider` is the native HostOwnershipProvider configured for
/// the trusted owner.
///
/// Example:
/// ```dart
/// try {
///   final lease = await ownership_provider.acquire(); // returns: HostOwnershipLease
///   await lease.release();
/// } on HostAlreadyOwnedException catch (error) {
///   print(error.os_user_id);
///   // prints: the identity of the user whose host lease is contested
/// }
/// ```
final class HostAlreadyOwnedException implements Exception {
  /// Creates an ownership conflict for the trusted [os_user_id].
  const HostAlreadyOwnedException({required this.os_user_id});

  /// Trusted operating-system identity whose host ownership is occupied.
  final String os_user_id;

  /// Identifies the contended OS user for diagnostics.
  @override
  String toString() => 'HostAlreadyOwnedException(user: $os_user_id)';
}
