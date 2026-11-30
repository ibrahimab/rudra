import '../../lifecycle/service_operation_step.dart';

import '../native/macos_service_commands.dart';

import 'macos_service_start_context.dart';
import 'macos_start_prerequisites.dart';

/// Establishes native registration when managed startup requires it.
///
/// Existing recognized registration is retained.
///
/// Native bootstrap is attempted at most once.
final class MacOsRegisterForStart
    implements ServiceOperationStep<MacOsServiceStartContext> {
  /// Creates a registration responsibility.
  ///
  /// [prerequisites] validates managed startup conditions.
  /// [commands] supplies explicit native registration.
  const MacOsRegisterForStart({
    required MacOsStartPrerequisites prerequisites,
    required MacOsServiceCommands commands,
  }) : _prerequisites = prerequisites,
       _commands = commands;

  /// Native startup prerequisite validation.
  final MacOsStartPrerequisites _prerequisites;

  /// Explicit native registration capability.
  final MacOsServiceCommands _commands;

  /// Registers the managed service when [context] establishes
  /// confirmed registration absence and valid startup prerequisites.
  ///
  /// Returns the resulting immutable startup evidence.
  ///
  /// Native bootstrap may initiate execution through RunAtLoad.
  @override
  Future<MacOsServiceStartContext> execute(
    MacOsServiceStartContext context,
  ) async {
    final observed = context.observed;

    await _prerequisites.validate(observed);

    if (observed.require_registration()) {
      return context;
    }

    final configuration = observed.require_installed();

    final result = await _commands.bootstrap(configuration.path);

    return (
      observed: observed,
      bootstrap_result: result,
      kickstart_result: context.kickstart_result,
    );
  }
}
