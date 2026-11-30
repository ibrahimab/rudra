import 'service_operation_step.dart';

/// Executes an explicitly ordered sequence of service operation steps.
///
/// [T] identifies the context shared by the supplied steps.
///
/// The runner retains no operation state between invocations.
///
/// Each invocation executes its steps sequentially and passes the
/// context returned by one step to the next.
///
/// Failed execution prevents subsequent steps from running.
/// Exceptions and their stack traces propagate without translation.
///
/// The runner does not perform rollback, retry failed operations,
/// acquire native ownership or dispose of operation-owned resources.
///
/// Consumers must establish the required execution and resource
/// lifetime guarantees around the complete operation.
///
/// Example:
/// ```dart
/// const runner = ServiceOperationRunner<ServiceStartContext>();
///
/// final result = await runner.run(
///   context: initial_context,
///   steps: [
///     inspect_configuration,
///     validate_prerequisites,
///     register_service,
///     activate_service,
///     verify_execution,
///   ],
/// );
/// ```
final class ServiceOperationRunner<T> {
  /// Creates a stateless service operation runner.
  ///
  /// Construction performs no operation execution or native
  /// resource acquisition.
  const ServiceOperationRunner();

  /// Executes [steps] sequentially using the supplied [context].
  ///
  /// Copies the complete step sequence before execution so that
  /// subsequent changes to the supplied collection cannot alter
  /// the active operation.
  ///
  /// Returns the final context produced by the sequence.
  ///
  /// An empty sequence returns the original context unchanged.
  ///
  /// Step collection and execution failures propagate to the caller.
  /// No subsequent step executes following an execution failure.
  ///
  /// Independent invocations are not implicitly serialized.
  Future<T> run({
    required T context,
    required Iterable<ServiceOperationStep<T>> steps,
  }) async {
    // Capture the declared operation before executing any step.
    // Changes to the caller's collection must not alter an
    // operation that has already started.
    final operation = List<ServiceOperationStep<T>>.unmodifiable(steps);

    var current = context;

    for (final step in operation) {
      // The next responsibility consumes the evidence returned
      // by the preceding successfully completed responsibility.
      current = await step.execute(current);
    }

    return current;
  }
}
