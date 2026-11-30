import 'dart:io';

import '../../lifecycle/service_operation_step.dart';

import '../native/macos_service_commands.dart';
import '../native/macos_service_observation.dart';
import '../native/macos_service_observer.dart';

/// Immutable evidence for an activation policy operation.
///
/// [observed] retains the most recent native service observation
/// obtained during this operation.
///
/// The observation may precede a subsequent mutation and must
/// not be treated as confirmation of that mutation's outcome.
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
///
/// Example:
/// ```dart
/// final step = MacOsSetServiceActivationPolicy(
///   commands: commands,
/// );
///
/// final context = await step.execute((
///   observed: await observer.observe(),
///   enabled: false,
///   policy_result: null,
/// ));
///
/// print(context.policy_result);
/// ```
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

    // An already satisfied activation policy requires no mutation,
    // irrespective of the managed process execution condition.
    if (observed.require_enabled() == context.enabled) {
      return context;
    }

    // Activation policy is associated with the native service label.
    // Reject an unknown or incompatible existing registration before
    // changing policy for that label.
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
///
/// Example:
/// ```dart
/// final step = MacOsVerifyServiceActivationPolicy(
///   observer: observer,
/// );
///
/// final verified_context = await step.execute(policy_context);
///
/// assert(
///   verified_context.observed.require_enabled() ==
///       verified_context.enabled,
/// );
/// ```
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

    // Successful launchctl execution does not establish that the
    // requested native activation override is currently observable.
    final enabled = observed.require_enabled();

    if (enabled != context.enabled) {
      throw StateError(
        'Requested native activation policy could not be confirmed. '
        'Expected enabled: ${context.enabled}; observed enabled: $enabled.',
      );
    }

    return (
      observed: observed,
      enabled: context.enabled,
      policy_result: context.policy_result,
    );
  }
}
