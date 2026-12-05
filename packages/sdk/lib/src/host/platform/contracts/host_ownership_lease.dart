/// Represents exclusive host ownership for an operating-system user.
///
/// Retains the underlying platform ownership resource until
/// explicitly released. The resource remains acquired throughout
/// application execution and persistence disposal.
///
/// A lease represents runtime ownership, independently of any
/// established workflow or its domain lifecycle.
///
/// Supply a platform ownership provider and an operation that disposes its
/// resources before it returns.
///
/// ```dart
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// Future<void> main() async {
///   Future<void> with_host_lease(
///     HostOwnershipProvider provider,
///     Future<void> Function() run_application,
///   ) async {
///     final lease = await provider.acquire(); // returns: HostOwnershipLease
///
///     try {
///       await run_application();
///     } finally {
///       await lease.release();
///     }
///   }
/// }
/// ```
abstract interface class HostOwnershipLease {
  /// Releases the acquired ownership resource.
  ///
  /// Returns after the underlying ownership mechanism has been
  /// released. Repeated calls after successful release have no
  /// additional effect.
  ///
  /// Platform-specific resource disposal failures propagate
  /// to the caller.
  Future<void> release();
}
