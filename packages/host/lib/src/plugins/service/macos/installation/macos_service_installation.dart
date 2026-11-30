import '../../lifecycle/service_operation_step.dart';

import '../macos_launch_agent_configuration_store.dart';
import '../native/macos_service_observation.dart';
import '../native/macos_service_observer.dart';

/// Immutable managed configuration installation evidence.
///
/// [observed] retains the most recent native service observation
/// obtained during this operation.
///
/// The observation may precede a subsequent mutation and must
/// not be treated as confirmation of that mutation's outcome.
typedef MacOsServiceInstallContext = ({MacOsServiceObservation observed});

/// Establishes canonical managed service configuration.
///
/// Existing compatible configuration and explicitly configured
/// startup policies remain unchanged.
///
/// Does not register, enable or activate the service.
///
/// Example:
/// ```dart
/// final step = MacOsInstallServiceConfiguration(
///   configuration: store,
/// );
///
/// final context = await step.execute((
///   observed: await observer.observe(),
/// ));
/// ```
final class MacOsInstallServiceConfiguration
    implements ServiceOperationStep<MacOsServiceInstallContext> {
  /// Creates configuration installation using [configuration].
  const MacOsInstallServiceConfiguration({
    required MacOsLaunchAgentConfigurationStore configuration,
  }) : _configuration = configuration;

  /// Explicit managed configuration filesystem capability.
  final MacOsLaunchAgentConfigurationStore _configuration;

  /// Installs configuration when required by [context].
  ///
  /// Confirmed native registration absence is required before
  /// establishing a new managed definition.
  ///
  /// Existing recognized configuration requires no mutation.
  @override
  Future<MacOsServiceInstallContext> execute(
    MacOsServiceInstallContext context,
  ) async {
    final observed = context.observed;

    // Existing recognized configuration may contain an explicitly
    // selected login startup policy. Preserve the existing definition.
    if (observed.require_configuration().configuration != null) {
      return context;
    }

    // Do not establish new managed configuration for a label that
    // may already belong to an incompatible native registration.
    if (observed.require_registration()) {
      throw StateError(
        'Existing native registration prevents configuration installation.',
      );
    }

    // The configuration store owns filesystem mutation and resource
    // revalidation. Native registration and activation remain separate.
    await _configuration.install();

    return context;
  }
}

/// Confirms recognized installed service configuration.
///
/// Example:
/// ```dart
/// final step = MacOsVerifyServiceInstallation(
///   observer: observer,
/// );
///
/// final verified_context = await step.execute(installation_context);
///
/// assert(verified_context.observed.status.is_installed);
/// ```
final class MacOsVerifyServiceInstallation
    implements ServiceOperationStep<MacOsServiceInstallContext> {
  /// Creates installation verification using [observer].
  const MacOsVerifyServiceInstallation({required MacOsServiceObserver observer})
    : _observer = observer;

  /// Read-only service observation capability.
  final MacOsServiceObserver _observer;

  /// Returns updated [context] evidence confirming installation.
  ///
  /// Does not require native activation or application readiness.
  @override
  Future<MacOsServiceInstallContext> execute(
    MacOsServiceInstallContext context,
  ) async {
    final observed = await _observer.observe();

    observed.require_installed();

    return (observed: observed);
  }
}
