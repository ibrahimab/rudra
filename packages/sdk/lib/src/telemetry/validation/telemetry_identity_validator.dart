import '../../validation/validation.dart';

import '../sampling/execution_telemetry_snapshot.dart';

/// Validates the source-local identity of an execution telemetry snapshot.
///
/// An execution ID of 0 yields telemetry.invalid_execution_id. The producer
/// allocates positive source-local IDs.
///
/// Example:
/// ```dart
/// final source = TelemetrySource();
/// try {
///   source.begin();
///   final snapshot = source.current.execution!;
///   final identity_issues = const TelemetryIdentityValidator()
///       .validate(snapshot)
///       .toList(); // returns: List<ValidationIssue>
///   assert(identity_issues.isEmpty);
/// } finally {
///   await source.close();
/// }
/// ```
final class TelemetryIdentityValidator
    implements Validator<ExecutionTelemetrySnapshot> {
  /// Creates a stateless execution identity validator.
  const TelemetryIdentityValidator();

  /// Validates the execution identity supplied by [value].
  ///
  /// Returns an issue when the identity is not positive.
  @override
  Iterable<ValidationIssue> validate(ExecutionTelemetrySnapshot value) sync* {
    if (value.execution_id <= 0) {
      yield const ValidationIssue(
        code: 'telemetry.invalid_execution_id',
        field: 'execution_id',
        message: 'Execution identity must be positive.',
      );
    }
  }
}
