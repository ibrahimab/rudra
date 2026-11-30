import 'host_service_status.dart';

/// Manages a native service for one trusted operating-system identity.
///
/// Concrete implementations own native service configuration,
/// registration, process lifecycle and activation policy.
///
/// Trusted composition establishes the managed identity and supplies
/// the appropriate platform implementation.
///
/// Construction and capability registration must not inspect, install,
/// activate or otherwise modify native service resources.
///
/// Operations must revalidate their native prerequisites before mutation.
/// Already satisfied requests must complete without unnecessary changes.
/// Incompatible resources must be rejected rather than silently replaced.
///
/// Native failures propagate to the caller. A failed operation may have
/// partially modified managed service resources; callers must inspect
/// their actual condition before subsequent execution.
///
/// Service management does not own application execution, workflow
/// persistence or authenticated client connectivity.
///
/// Example:
/// ```dart
/// final service = registry.require<HostServiceManager>();
/// final status = await service.inspect();
///
/// if (status.is_installed && status.is_enabled == true) {
///   await service.start();
/// }
/// ```
abstract interface class HostServiceManager {
  /// Inspects the current native service state without mutation.
  ///
  /// Returns an immutable observation of managed configuration,
  /// activation policy, registration and process execution.
  ///
  /// Individual conditions that cannot be established reliably
  /// must be represented as unknown.
  ///
  /// Inspection failures that prevent a trustworthy observation
  /// propagate to the caller.
  Future<HostServiceStatus> inspect();

  /// Establishes the managed native service configuration.
  ///
  /// Newly established configuration must not request automatic
  /// login startup or automatic process restart.
  ///
  /// Existing compatible configuration and explicitly configured
  /// activation policies are preserved.
  ///
  /// Does not start the service or implicitly provision executable,
  /// storage, authorization or application runtime resources.
  ///
  /// Completes when valid managed configuration has been confirmed.
  /// Configuration and native operation failures propagate.
  Future<void> install();

  /// Removes the managed native service configuration.
  ///
  /// Requires the managed process to be stopped.
  /// An inactive registered service may be unregistered as part
  /// of removing its configuration.
  ///
  /// Does not terminate an active service implicitly, remove
  /// unrelated services or remove application installation resources.
  ///
  /// Completes when managed service removal has been confirmed.
  /// Ownership conflicts and native operation failures propagate.
  Future<void> uninstall();

  /// Starts the configured native service.
  ///
  /// Requires compatible installed configuration and an activation
  /// policy that permits execution.
  ///
  /// May establish native registration when required for activation.
  /// Does not implicitly install or enable the service.
  ///
  /// Completes when managed process execution has been confirmed.
  /// This does not establish authenticated application readiness.
  ///
  /// Conflicts, startup failures and unconfirmed execution propagate.
  Future<void> start();

  /// Gracefully stops the managed native service.
  ///
  /// Targets only the service owned by this manager.
  /// Unrelated processes, including independently started foreground
  /// hosts, must not be terminated.
  ///
  /// Preserves installed configuration and activation policy.
  /// May retire native registration when necessary to stop execution.
  ///
  /// Completes when managed process termination has been confirmed.
  /// Native shutdown failures and unconfirmed termination propagate.
  Future<void> stop();

  /// Permits subsequent managed service activation.
  ///
  /// Requires compatible installed service configuration.
  /// Does not implicitly start the service or configure automatic
  /// login startup.
  ///
  /// Completes when the requested activation policy is confirmed.
  /// Native operation failures propagate.
  Future<void> enable();

  /// Prevents subsequent managed service activation.
  ///
  /// Requires compatible installed service configuration.
  /// Does not implicitly terminate an executing process or modify
  /// the configured automatic login startup policy.
  ///
  /// Completes when the requested activation policy is confirmed.
  /// Native operation failures propagate.
  Future<void> disable();

  /// Configures automatic startup on user login.
  ///
  /// [enabled] determines whether the native service configuration
  /// requests automatic startup on subsequent user login.
  ///
  /// Does not implicitly start, stop, enable or disable the service.
  ///
  /// Implementations may require an inactive or unregistered service
  /// before changing its configuration. Such prerequisites must be
  /// validated rather than satisfied through implicit lifecycle actions.
  ///
  /// Completes when the requested configuration has been confirmed.
  /// Unsupported configuration, conflicts and native failures propagate.
  Future<void> set_start_on_login(bool enabled);
}
