/// Identifies incompatible ownership between host execution and installation.
///
/// Native implementations retain platform-specific diagnostic information.
///
/// Consumers may classify this exception as a temporary operational conflict
/// without depending on a concrete platform implementation.
///
/// When native ownership conflicts with the requested installation phase, the
/// caller can report the trusted ownership boundary that prevented progress.
///
/// On a provisioned macOS host, the native installer lease reports ownership
/// contention through this exception.
///
/// Example:
/// ```dart
/// try {
///   final lease = await const MacOsInstallationOwnership().acquire_installer();
///   // returns: MacOsInstallationLease
///   await lease.release();
/// } on HostInstallationBusyException {
///   // The competing installation operation still owns the lease.
///   rethrow;
/// }
/// ```
abstract interface class HostInstallationBusyException implements Exception {}
