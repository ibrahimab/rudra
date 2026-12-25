import 'package:rudra_validation/rudra_validation.dart';

import '../sampling/execution_progress_snapshot.dart';
import 'progress_validation_facts.dart';

/// Validates the observation count attributed to the latest sample interval.
///
/// Two successful entries and one issue permit a latest sample count from zero
/// through three. A larger count contradicts the execution total.
///
/// Example:
/// ```dart
/// final source = ProgressSource();
/// try {
///   source.begin();
///   final snapshot = source.current.execution!;
///   final sample_issues = const ProgressSampleValidator()
///       .validate(snapshot)
///       .toList(); // returns: List<ValidationIssue>
///   assert(sample_issues.isEmpty);
/// } finally {
///   await source.close();
/// }
/// ```
final class ProgressSampleValidator
    implements Validator<ExecutionProgressSnapshot> {
  /// Creates a stateless sample measurement validator.
  const ProgressSampleValidator();

  /// Evaluates the latest sample count supplied by [value].
  ///
  /// Returns an issue for negative counts or counts exceeding the
  /// independently established execution-wide observation total.
  @override
  Iterable<ValidationIssue> validate(ExecutionProgressSnapshot value) sync* {
    if (value.sample_observations < 0) {
      yield const ValidationIssue(
        code: 'telemetry.negative_sample_count',
        field: 'sample_observations',
        message: 'The sample observation count cannot be negative.',
      );

      return;
    }

    final total = ProgressValidationFacts.total_observations(value);

    // Invalid source counters prevent this consistency check from
    // establishing a meaningful upper bound.
    if (total == null) {
      return;
    }

    if (value.sample_observations > total) {
      yield const ValidationIssue(
        code: 'telemetry.sample_exceeds_observations',
        field: 'sample_observations',
        message: 'Sample observations cannot exceed total observations.',
      );
    }
  }
}
