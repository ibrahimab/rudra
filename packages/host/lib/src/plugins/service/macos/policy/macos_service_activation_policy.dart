import 'dart:io';

import '../../lifecycle/service_operation_step.dart';

import '../native/macos_service_commands.dart';
import '../native/macos_service_observation.dart';
import '../native/macos_service_observer.dart';

/// Immutable evidence for an activation policy operation.
///
/// [observed] describes the latest native service condition.
/// [enabled] is the explicitly requested activation policy.
/// [policy_result] retains the successful native mutation result
/// when a policy change was required.
typedef MacOsServiceActivationContext = ({
  MacOsServiceObservation observed,
  bool enabled,
  ProcessResult? policy_result,
});

/// Establishes an explicitly requested native activation policy.
///
/// Requires compatible installed configuration.
///
/// Does not implicitly register, start or terminate the service.
final class MacOsSetServiceActivationPolicy
    implements ServiceOperationStep<MacOsServiceActivationContext> {
  /// Creates activation policy mutation using [commands].
  const MacOsSetServiceActivationPolicy({
    required MacOsServiceCommands commands,
  }) : _commands = commands;

  /// Explicit native activation policy capability.
  final MacOsServiceCommands _commands;

  /// Establishes the activation policy requested by [context].
  ///
  /// An already satisfied policy requires no native mutation.
  ///
  /// Unknown policy and incompatible native registration prevent
  /// mutation.
  @override
  Future<MacOsServiceActivationContext> execute(
    MacOsServiceActivationContext context,
  ) async {
    final observed = context.observed;

    observed.require_installed();

    if (observed.require_enabled() == context.enabled) {
      return context;
    }

    observed.require_registration();

    final result = await _commands.set_enabled(context.enabled);

    return (
      observed: observed,
      enabled: context.enabled,
      policy_result: result,
    );
  }
}

/// Confirms the requested native activation policy.
final class MacOsVerifyServiceActivationPolicy
    implements ServiceOperationStep<MacOsServiceActivationContext> {
  /// Creates activation policy verification using [observer].
  const MacOsVerifyServiceActivationPolicy({
    required MacOsServiceObserver observer,
  }) : _observer = observer;

  /// Read-only native service observation capability.
  final MacOsServiceObserver _observer;

  /// Returns updated [context] evidence confirming the requested policy.
  ///
  /// Unknown and inconsistent activation policy observations fail.
  @override
  Future<MacOsServiceActivationContext> execute(
    MacOsServiceActivationContext context,
  ) async {
    final observed = await _observer.observe();

    observed.require_installed();

    if (observed.require_enabled() != context.enabled) {
      throw StateError(
        'Requested native activation policy could not be confirmed.',
      );
    }

    return (
      observed: observed,
      enabled: context.enabled,
      policy_result: context.policy_result,
    );
  }
}
