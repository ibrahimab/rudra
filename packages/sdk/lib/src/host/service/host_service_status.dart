/// Observed condition of managed host service configuration.
///
/// Configuration installation is independent of native service
/// registration, activation policy and process execution.
enum HostServiceInstallation {
  /// No managed service configuration exists.
  absent,

  /// Valid managed service configuration exists.
  installed,

  /// Existing configuration cannot safely be managed by Rudra.
  incompatible,

  /// Configuration state could not be established reliably.
  unknown,
}

/// Immutable observation of native host service state.
///
/// Each property describes an independently observed responsibility.
/// A nullable boolean distinguishes an unknown condition from a
/// confirmed negative observation.
///
/// This status does not establish application readiness, authenticated
/// connectivity or workflow availability.
///
/// Native observations may be collected at different times and must
/// not be treated as an atomic operating-system snapshot.
///
/// Example:
/// ```dart
/// const status = HostServiceStatus(
///   installation: HostServiceInstallation.installed,
///   is_enabled: true,
///   is_registered: false,
///   is_running: false,
///   start_on_login: false,
/// );
///
/// print(status.is_installed);
/// ```
final class HostServiceStatus {
  /// Creates an immutable observation of native service state.
  ///
  /// [installation] describes managed configuration validity.
  /// [is_enabled] describes native activation policy.
  /// [is_registered] describes native service registration.
  /// [is_running] describes managed process execution.
  /// [start_on_login] describes configured automatic login startup.
  ///
  /// Nullable observations must explicitly use null when the
  /// corresponding condition cannot be established reliably.
  const HostServiceStatus({
    required this.installation,
    required this.is_enabled,
    required this.is_registered,
    required this.is_running,
    required this.start_on_login,
  });

  /// Observed condition of managed service configuration.
  final HostServiceInstallation installation;

  /// Whether native policy permits managed service activation.
  ///
  /// Null indicates that the activation policy is unknown.
  final bool? is_enabled;

  /// Whether the service definition is currently registered
  /// with the native service manager.
  ///
  /// Null indicates that registration could not be established.
  final bool? is_registered;

  /// Whether the native manager reports an executing service process.
  ///
  /// This does not establish authenticated application readiness.
  /// Null indicates that process execution could not be established.
  final bool? is_running;

  /// Whether automatic startup on user login is configured.
  ///
  /// Configuration alone does not establish that native activation
  /// policy permits startup.
  /// Null indicates that the configured policy is unknown.
  final bool? start_on_login;

  /// Whether valid managed service configuration has been confirmed.
  ///
  /// False indicates that installation has not been confirmed.
  /// Inspect [installation] to distinguish absence, incompatibility
  /// and an unknown condition.
  bool get is_installed => installation == HostServiceInstallation.installed;
}
