/// Encapsulates one independently executable service operation
/// responsibility.
///
/// [T] identifies the operation-specific context exchanged
/// between lifecycle steps.
///
/// Implementations consume the supplied context and return the
/// resulting context, including any newly established evidence.
///
/// Steps should preserve immutable context semantics rather than
/// modifying previously supplied observations.
///
/// Each implementation owns its dependencies, prerequisites,
/// native operations and resulting evidence.
///
/// Execution failures propagate to the caller. A failed step may
/// have partially modified native resources.
///
/// Constructing a step must not execute its operation.
///
/// Example:
/// ```dart
/// final class IncrementStep implements ServiceOperationStep<int> {
///   @override
///   Future<int> execute(int context) async {
///     return context + 1;
///   }
/// }
/// ```
abstract interface class ServiceOperationStep<T> {
  /// Executes the responsibility using the supplied [context].
  ///
  /// Returns the resulting operation context.
  ///
  /// Implementations may return the original context when no
  /// additional evidence or state change is required.
  ///
  /// Execution and validation failures propagate to the caller.
  Future<T> execute(T context);
}
