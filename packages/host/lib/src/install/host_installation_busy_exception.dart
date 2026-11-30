/// Identifies incompatible ownership between host execution and installation.
///
/// Native implementations retain platform-specific diagnostic information.
///
/// Consumers may classify this exception as a temporary operational conflict
/// without depending on a concrete platform implementation.
abstract interface class HostInstallationBusyException implements Exception {}
