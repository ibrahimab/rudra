import '../../lifecycle/service_operation_step.dart';

import '../native/macos_service_commands.dart';

import 'macos_service_stop_context.dart';

/// Requests graceful termination of a recognized managed service.
///
/// An inactive or unregistered managed service requires no
/// termination request.
///
/// Independently executing foreground hosts are not targeted.
///
/// Example:
/// ```dart
/// final step = MacOsRequestServiceShutdown(
///   commands: commands,
/// );
///
/// final context = await step.execute((
///   observed: await observer.observe(),
///   termination_result: null,
/// ));
///
/// print(context.termination_result);
/// ```
final class MacOsRequestServiceShutdown
    implements ServiceOperationStep<MacOsServiceStopContext> {
  /// Creates a shutdown responsibility using [commands].
  const MacOsRequestServiceShutdown({required MacOsServiceCommands commands})
    : _commands = commands;

  /// Explicit native graceful termination capability.
  final MacOsServiceCommands _commands;

  /// Requests managed termination when established by [context].
  ///
  /// Returns immutable evidence of the native termination request.
  ///
  /// No arbitrary PID signalling or forced termination is performed.
  @override
  Future<MacOsServiceStopContext> execute(
    MacOsServiceStopContext context,
  ) async {
    final observed = context.observed;

    observed.require_configuration();

    // Confirmed managed inactivity requires no termination request.
    // Unknown execution and incompatible registrations propagate
    // through the prerequisite instead of authorizing signalling.
    if (!observed.require_running()) {
      return context;
    }

    final result = await _commands.terminate();

    return (observed: observed, termination_result: result);
  }
}
