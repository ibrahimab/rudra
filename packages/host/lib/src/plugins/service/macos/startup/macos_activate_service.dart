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
///
/// Example:
/// ```dart
/// final step = MacOsActivateService(
///   prerequisites: prerequisites,
///   verification: verification,
///   commands: commands,
/// );
///
/// final activated_context = await step.execute(registered_context);
///
/// print(activated_context.kickstart_result);
/// ```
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
  ///
  /// Revalidates native registration and startup prerequisites
  /// before requesting explicit activation.
  ///
  /// Native operation and verification failures propagate.
  @override
  Future<MacOsServiceStartContext> execute(
    MacOsServiceStartContext context,
  ) async {
    if (_bootstrap_requested_execution(context)) {
      return context;
    }

    // Bootstrap success alone does not establish registration.
    // Obtain current native evidence before deciding whether
    // explicit activation is necessary.
    final observed = await _verification.wait_for_registration();

    await _prerequisites.validate(observed);

    // Execution may already have started since the preceding
    // registration responsibility. Never replace that process.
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

  /// Determines whether the current [context] contains evidence of
  /// bootstrap performed using an automatic-start definition.
  ///
  /// RunAtLoad requests native process execution when the definition
  /// is loaded.
  ///
  /// A successful bootstrap with this policy must be followed by
  /// execution verification rather than another activation request.
  ///
  /// Returns false for existing registrations or newly registered
  /// manual-start definitions.
  ///
  /// This does not establish that bootstrap activation succeeded.
  bool _bootstrap_requested_execution(MacOsServiceStartContext context) {
    final configuration = context.observed.require_installed().configuration!;

    return context.bootstrap_result != null && configuration.start_on_login;
  }
}
