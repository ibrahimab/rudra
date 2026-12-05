/// Reports incompatible managed service configuration or filesystem
/// resources that Rudra must not silently adopt, repair or replace.
///
/// Example
///
/// An unexpected legacy agent definition can block explicit login configuration
/// until the intended installation is reconciled.
final class MacOsLaunchAgentConfigurationConflict implements Exception {
  /// Creates a conflict describing [message] at [path].
  const MacOsLaunchAgentConfigurationConflict(this.message, this.path);

  /// Description of the incompatible resource.
  final String message;

  /// Pathname of the incompatible resource.
  final String path;

  /// Returns a diagnostic description of the conflict.
  @override
  String toString() => 'LaunchAgent configuration conflict: $message ($path)';
}
