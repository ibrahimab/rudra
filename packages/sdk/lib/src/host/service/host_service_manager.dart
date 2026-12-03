/// Runs Rudra's explicit background host lifecycle for the current user.
///
/// Installation remains a separate operation. Implementations may offer
/// provisioning during startup and must confirm authenticated readiness.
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
}
