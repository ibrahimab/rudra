/// Manages Rudra's background host and automatic login for the current user.
///
/// Installation remains a separate operation. Implementations may offer
/// provisioning during startup and must confirm authenticated readiness.
///
/// The CLI delegates a user-confirmed host start with callbacks for decisions
/// and diagnostics. The platform implementation owns provisioning and
/// authenticated readiness.
///
/// `service` is the HostServiceManager resolved from the host platform
/// registry. Supply the interactive `confirm_provisioning` callback and call
/// start after the user requests it.
///
/// Example:
/// ```dart
/// final ready = await service.start(
///   confirm: confirm_provisioning,
///   report: stdout.writeln,
/// );
/// ```
abstract interface class HostServiceManager {
  /// Starts the host or confirms an existing compatible host is ready.
  ///
  /// [confirm] asks for consent to provision resources or register login
  /// startup. [report] presents application progress and native login status.
  /// Returns false when required provisioning is declined.
  Future<bool> start({
    required Future<bool> Function(String prompt) confirm,
    required void Function(String message) report,
  });

  /// Gracefully stops an identified managed host and confirms termination.
  ///
  /// An inactive host satisfies the request. An independently started
  /// foreground host or an unconfirmed shutdown causes failure.
  Future<void> stop();

  /// Sets automatic startup at login for a compatible installed host.
  ///
  /// [enabled] requests registration when true and unregistration when false.
  /// [report] presents the resulting login configuration or required approval.
  /// Login configuration does not establish runtime readiness. Disabling an
  /// existing registration must refuse if unregistration could stop an active
  /// host.
  Future<void> set_login_enabled({
    required bool enabled,
    required void Function(String message) report,
  });
}
