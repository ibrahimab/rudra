import 'dart:io';

import '../../lifecycle/service_operation_step.dart';

import '../macos_launch_agent_configuration_store.dart';
import '../native/macos_inactive_registration_retirement.dart';
import '../native/macos_service_observation.dart';
import '../native/macos_service_observer.dart';

/// Immutable managed configuration removal evidence.
///
/// [observed] retains the most recent native service observation
/// obtained during this operation.
///
/// The observation may precede a subsequent mutation and must
/// not be treated as confirmation of that mutation's outcome.
///
/// [bootout_result] retains the successful removal of an inactive
/// native registration when required.
typedef MacOsServiceUninstallContext = ({
  MacOsServiceObservation observed,
  ProcessResult? bootout_result,
});

/// Establishes native registration absence before configuration removal.
///
/// Requires existing managed execution to be inactive.
///
/// Example:
/// ```dart
/// final step = MacOsRetireServiceForUninstall(
///   retirement: retirement,
/// );
///
/// final context = await step.execute((
///   observed: await observer.observe(),
///   bootout_result: null,
/// ));
///
/// print(context.bootout_result);
/// ```
final class MacOsRetireServiceForUninstall
    implements ServiceOperationStep<MacOsServiceUninstallContext> {
  /// Creates registration retirement using [retirement].
  const MacOsRetireServiceForUninstall({
    required MacOsInactiveRegistrationRetirement retirement,
  }) : _retirement = retirement;

  /// Explicit inactive registration retirement capability.
  final MacOsInactiveRegistrationRetirement _retirement;

  /// Retires an inactive registration described by [context].
  ///
  /// Returns updated registration removal evidence.
  @override
  Future<MacOsServiceUninstallContext> execute(
    MacOsServiceUninstallContext context,
  ) async {
    final evidence = await _retirement.retire(context.observed);

    return (
      observed: evidence.observed,
      bootout_result: evidence.bootout_result,
    );
  }
}

/// Removes recognized managed configuration.
///
/// Native registration absence is revalidated before removal.
///
/// Example:
/// ```dart
/// final step = MacOsRemoveServiceConfiguration(
///   configuration: store,
///   observer: observer,
/// );
///
/// final context = await step.execute(retired_context);
/// ```
final class MacOsRemoveServiceConfiguration
    implements ServiceOperationStep<MacOsServiceUninstallContext> {
  /// Creates configuration removal.
  ///
  /// [configuration] supplies filesystem removal.
  /// [observer] supplies current native prerequisite observations.
  const MacOsRemoveServiceConfiguration({
    required MacOsLaunchAgentConfigurationStore configuration,
    required MacOsServiceObserver observer,
  }) : _configuration = configuration,
       _observer = observer;

  /// Managed configuration filesystem capability.
  final MacOsLaunchAgentConfigurationStore _configuration;

  /// Read-only native service observation capability.
  final MacOsServiceObserver _observer;

  /// Removes configuration after revalidating [context] prerequisites.
  ///
  /// Existing configuration absence requires no filesystem mutation.
  @override
  Future<MacOsServiceUninstallContext> execute(
    MacOsServiceUninstallContext context,
  ) async {
    // Registration retirement and filesystem removal are separate
    // native operations. Reobserve registration before removing
    // the definition rather than trusting earlier absence evidence.
    final observed = await _observer.observe();

    final configuration = observed.require_configuration();

    if (observed.require_registration()) {
      throw StateError(
        'Native registration must be absent before configuration removal.',
      );
    }

    // Already absent configuration requires no filesystem mutation.
    if (configuration.configuration != null) {
      await _configuration.uninstall();
    }

    return (observed: observed, bootout_result: context.bootout_result);
  }
}

/// Confirms managed configuration and native registration absence.
///
/// Example:
/// ```dart
/// final step = MacOsVerifyServiceUninstallation(
///   observer: observer,
/// );
///
/// final verified_context = await step.execute(removal_context);
///
/// assert(
///   verified_context.observed.status.installation ==
///       HostServiceInstallation.absent,
/// );
/// ```
final class MacOsVerifyServiceUninstallation
    implements ServiceOperationStep<MacOsServiceUninstallContext> {
  /// Creates removal verification using [observer].
  const MacOsVerifyServiceUninstallation({
    required MacOsServiceObserver observer,
  }) : _observer = observer;

  /// Read-only native service observation capability.
  final MacOsServiceObserver _observer;

  /// Returns updated [context] evidence confirming service removal.
  ///
  /// Incompatible, retained or unknown resources prevent success.
  @override
  Future<MacOsServiceUninstallContext> execute(
    MacOsServiceUninstallContext context,
  ) async {
    final observed = await _observer.observe();

    _require_service_removed(observed);

    return (observed: observed, bootout_result: context.bootout_result);
  }

  /// Confirms that [observed] establishes complete managed service
  /// configuration and registration removal.
  ///
  /// Removing the property list alone does not establish native
  /// unregistration. Removing native registration alone does not
  /// establish filesystem configuration removal.
  ///
  /// Both conditions must be confirmed independently.
  ///
  /// Throws [StateError] when configuration or registration remains.
  /// Incompatible and unknown native observations propagate.
  void _require_service_removed(MacOsServiceObservation observed) {
    final configuration = observed.require_configuration();

    if (configuration.configuration != null) {
      throw StateError('Managed service configuration remains installed.');
    }

    if (observed.require_registration()) {
      throw StateError('Managed native service registration remains present.');
    }
  }
}
