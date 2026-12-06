/// Reports unconfirmed release of traversal execution resources.
///
/// Retains disposal failures and any preceding execution failure.
///
/// A traversal producing this exception must not be represented
/// as successfully completed or successfully cancelled.
///
/// If traversal fails and release also fails, inspect the disposal exception
/// for both facts before making another attempt.
///
/// `execution` is the active TraversalExecution. Handle resource release
/// failures separately from a successful traversal result.
///
/// Example:
/// ```dart
/// try {
///   final result = await execution.run(); // returns: TraversalResult
/// } on TraversalDisposalException catch (error) {
///   final release_failures = error.failures;
///   final earlier_failure = error.execution_error;
///   rethrow;
/// }
/// ```
final class TraversalDisposalException implements Exception {
  /// Creates a traversal disposal failure.
  ///
  /// [failures] contains the observed resource release failures.
  /// [execution_error] preserves a preceding execution failure,
  /// when applicable.
  TraversalDisposalException({
    required Iterable<Object> failures,
    this.execution_error,
  }) : failures = List<Object>.unmodifiable(failures);

  /// Immutable resource disposal failures.
  final List<Object> failures;

  /// Execution failure preceding disposal, when applicable.
  final Object? execution_error;

  /// Returns a diagnostic summary without exposing native details.
  @override
  String toString() =>
      'Traversal resource disposal failed: '
      '${failures.length} failure(s).';
}
