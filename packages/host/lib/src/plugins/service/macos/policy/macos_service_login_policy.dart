import 'dart:io';

import '../../lifecycle/service_operation_step.dart';

import '../macos_launch_agent_configuration_store.dart';
import '../native/macos_inactive_registration_retirement.dart';
import '../native/macos_service_observation.dart';
import '../native/macos_service_observer.dart';

/// Immutable evidence for an automatic login startup operation.
///
/// [observed] retains the latest service condition.
/// [start_on_login] identifies the explicitly requested policy.
/// [bootout_result] retains the removal of an inactive registration
/// when required before configuration replacement.
typedef MacOsServiceLoginContext = ({
  MacOsServiceObservation observed,
  bool start_on_login,
  ProcessResult? bootout_result,
});

/// Retires an inactive registration before an actual login policy change.
///
/// Already satisfied configuration does not require inactivity
/// or native unregistration.
///
/// Active services must be explicitly stopped by the caller.
final class MacOsRetireServiceForLoginPolicy
    implements ServiceOperationStep<MacOsServiceLoginContext> {
  /// Creates login policy preparation using [retirement].
  const MacOsRetireServiceForLoginPolicy({
    required MacOsInactiveRegistrationRetirement retirement,
  }) : _retirement = retirement;

  /// Explicit inactive registration retirement capability.
  final MacOsInactiveRegistrationRetirement _retirement;

  /// Establishes registration absence when required by [context].
  ///
  /// Does not implicitly terminate an executing service.
  @override
  Future<MacOsServiceLoginContext> execute(
    MacOsServiceLoginContext context,
  ) async {
    final configuration = context.observed.require_installed().configuration!;

    if (configuration.start_on_login == context.start_on_login) {
      return context;
    }

    final evidence = await _retirement.retire(context.observed);

    return (
      observed: evidence.observed,
      start_on_login: context.start_on_login,
      bootout_result: evidence.bootout_result,
    );
  }
}

/// Updates canonical automatic login startup configuration.
///
/// Requires native registration absence for an actual replacement.
///
/// Native enablement and managed process execution are not changed.
final class MacOsWriteServiceLoginPolicy
    implements ServiceOperationStep<MacOsServiceLoginContext> {
  /// Creates login policy mutation.
  ///
  /// [configuration] supplies explicit configuration replacement.
  /// [observer] supplies current native prerequisite observations.
  const MacOsWriteServiceLoginPolicy({
    required MacOsLaunchAgentConfigurationStore configuration,
    required MacOsServiceObserver observer,
  }) : _configuration = configuration,
       _observer = observer;

  /// Managed configuration filesystem capability.
  final MacOsLaunchAgentConfigurationStore _configuration;

  /// Read-only native service observation capability.
  final MacOsServiceObserver _observer;

  /// Establishes the automatic login policy requested by [context].
  ///
  /// Revalidates configuration and native registration before
  /// performing an actual replacement.
  @override
  Future<MacOsServiceLoginContext> execute(
    MacOsServiceLoginContext context,
  ) async {
    final observed = await _observer.observe();

    final configuration = observed.require_installed().configuration!;

    if (configuration.start_on_login != context.start_on_login) {
      // Editing an already loaded definition would leave launchd
      // retaining the previous startup policy.
      if (observed.require_registration()) {
        throw StateError(
          'Native registration must be absent before '
          'configuration replacement.',
        );
      }

      await _configuration.set_start_on_login(context.start_on_login);
    }

    return (
      observed: observed,
      start_on_login: context.start_on_login,
      bootout_result: context.bootout_result,
    );
  }
}

/// Confirms the requested automatic login startup configuration.
final class MacOsVerifyServiceLoginPolicy
    implements ServiceOperationStep<MacOsServiceLoginContext> {
  /// Creates login policy verification using [observer].
  const MacOsVerifyServiceLoginPolicy({required MacOsServiceObserver observer})
    : _observer = observer;

  /// Read-only native service observation capability.
  final MacOsServiceObserver _observer;

  /// Returns updated [context] evidence confirming the requested
  /// automatic login startup policy.
  ///
  /// Does not establish native activation permission.
  @override
  Future<MacOsServiceLoginContext> execute(
    MacOsServiceLoginContext context,
  ) async {
    final observed = await _observer.observe();

    final configuration = observed.require_installed().configuration!;

    if (configuration.start_on_login != context.start_on_login) {
      throw StateError(
        'Requested automatic login startup policy '
        'could not be confirmed.',
      );
    }

    return (
      observed: observed,
      start_on_login: context.start_on_login,
      bootout_result: context.bootout_result,
    );
  }
}
