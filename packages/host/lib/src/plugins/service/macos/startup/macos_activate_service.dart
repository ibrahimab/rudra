import '../../lifecycle/service_operation_step.dart';

import '../native/macos_service_commands.dart';
import '../native/macos_service_verification.dart';

import 'macos_service_start_context.dart';
import 'macos_start_prerequisites.dart';

/// Requests explicit managed execution when registration has not
/// already requested automatic execution.
///
/// Never requests forced replacement of an existing process.
///
/// A successful bootstrap with RunAtLoad enabled is followed by
/// verification rather than a second activation request.
final class MacOsActivateService
    implements ServiceOperationStep<MacOsServiceStartContext> {
  /// Creates an activation responsibility.
  ///
  /// [prerequisites] validates activation conditions.
  /// [verification] establishes the current registered condition.
  /// [commands] supplies explicit native activation.
  const MacOsActivateService({
    required MacOsStartPrerequisites prerequisites,
    required MacOsServiceVerification verification,
    required MacOsServiceCommands commands,
  }) : _prerequisites = prerequisites,
       _verification = verification,
       _commands = commands;

  /// Native startup prerequisite validation.
  final MacOsStartPrerequisites _prerequisites;

  /// Bounded read-only native verification.
  final MacOsServiceVerification _verification;

  /// Explicit native activation capability.
  final MacOsServiceCommands _commands;

  /// Activates the registered service when required by [context].
  ///
  /// Returns immutable evidence of any explicit activation request.
  ///
  /// Does not repeat activation requested by the current bootstrap.
  @override
  Future<MacOsServiceStartContext> execute(
    MacOsServiceStartContext context,
  ) async {
    final configuration = context.observed.require_installed().configuration!;

    // RunAtLoad makes bootstrap an activation operation as well
    // as a registration operation. Do not retry its execution.
    if (context.bootstrap_result != null && configuration.start_on_login) {
      return context;
    }

    final observed = await _verification.wait_for_registration();

    await _prerequisites.validate(observed);

    if (observed.require_running()) {
      return (
        observed: observed,
        bootstrap_result: context.bootstrap_result,
        kickstart_result: context.kickstart_result,
      );
    }

    final result = await _commands.kickstart();

    return (
      observed: observed,
      bootstrap_result: context.bootstrap_result,
      kickstart_result: result,
    );
  }
}
