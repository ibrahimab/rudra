import 'package:rudra_validation/rudra_validation.dart';

import '../sampling/execution_progress_snapshot.dart';

/// Validates the source-local identity of an execution progress snapshot.
///
/// An execution ID of 0 yields telemetry.invalid_execution_id. The producer
/// allocates positive source-local IDs.
///
/// Example:
/// ```dart
/// final source = ProgressSource();
/// try {
///   source.begin();
///   final snapshot = source.current.execution!;
///   final identity_issues = const ProgressIdentityValidator()
///       .validate(snapshot)
///       .toList(); // returns: List<ValidationIssue>
///   assert(identity_issues.isEmpty);
/// } finally {
///   await source.close();
/// }
/// ```
final class ProgressIdentityValidator
    implements Validator<ExecutionProgressSnapshot> {
  /// Creates a stateless execution identity validator.
  const ProgressIdentityValidator();

  /// Validates the execution identity supplied by [value].
  ///
  /// Returns an issue when the identity is not positive.
  @override
  Iterable<ValidationIssue> validate(ExecutionProgressSnapshot value) sync* {
    if (value.execution_id <= 0) {
      yield const ValidationIssue(
        code: 'telemetry.invalid_execution_id',
        field: 'execution_id',
        message: 'Execution identity must be positive.',
      );
    }
  }
}
