import '../../lifecycle/service_operation_step.dart';

import '../macos_launch_agent_configuration_store.dart';
import '../native/macos_service_observation.dart';
import '../native/macos_service_observer.dart';

/// Immutable managed configuration installation evidence.
///
/// [observed] describes the configuration and native service
/// condition established during the operation.
typedef MacOsServiceInstallContext = ({MacOsServiceObservation observed});

/// Establishes canonical managed service configuration.
///
/// Existing compatible configuration and explicitly configured
/// startup policies remain unchanged.
///
/// Does not register, enable or activate the service.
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

    await _configuration.install();

    return context;
  }
}

/// Confirms recognized installed service configuration.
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
