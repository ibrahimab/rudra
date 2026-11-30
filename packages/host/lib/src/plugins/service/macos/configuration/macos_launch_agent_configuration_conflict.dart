/// Reports incompatible managed service configuration or filesystem
/// resources that Rudra must not silently adopt, repair or replace.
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
