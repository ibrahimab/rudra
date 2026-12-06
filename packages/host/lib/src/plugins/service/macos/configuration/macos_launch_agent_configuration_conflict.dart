/// Reports incompatible managed service configuration or filesystem
/// resources that Rudra must not silently adopt, repair or replace.
///
/// An unexpected legacy agent definition can block explicit login configuration
/// until the intended installation is reconciled.
///
/// Run on macOS to validate the effective user’s login agent directory.
///
/// Example:
/// ```dart
/// final user = await DarwinDirectoryServices().resolve_uid(macos_effective_uid());
/// // returns: DarwinUserIdentity
/// final validation = MacOsLaunchAgentDirectoryValidation(user: user);
/// try {
///   final home = await validation.resolve_home();
/// } on MacOsLaunchAgentConfigurationConflict catch (error) {
///   final conflicting_path = error.path;
/// }
/// ```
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
