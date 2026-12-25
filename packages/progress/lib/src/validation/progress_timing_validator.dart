import 'package:rudra_validation/rudra_validation.dart';

import '../sampling/execution_progress_snapshot.dart';

/// Validates monotonic execution and sampling durations.
///
/// A 250 ms sample is valid at 1 s elapsed. A sample longer than 1 s would span
/// time before the execution began.
///
/// Example:
/// ```dart
/// final source = ProgressSource();
/// try {
///   source.begin();
///   final snapshot = source.current.execution!;
///   final timing_issues = const ProgressTimingValidator()
///       .validate(snapshot)
///       .toList(); // returns: List<ValidationIssue>
///   assert(timing_issues.isEmpty);
/// } finally {
///   await source.close();
/// }
/// ```
final class ProgressTimingValidator
    implements Validator<ExecutionProgressSnapshot> {
  /// Creates a stateless progress timing validator.
  const ProgressTimingValidator();

  /// Evaluates the execution and sample durations supplied by [value].
  ///
  /// A sample interval cannot exceed the established execution duration.
  @override
  Iterable<ValidationIssue> validate(ExecutionProgressSnapshot value) sync* {
    if (value.elapsed.isNegative) {
      yield const ValidationIssue(
        code: 'telemetry.negative_elapsed',
        field: 'elapsed',
        message: 'Execution duration cannot be negative.',
      );
    }

    if (value.sample_elapsed.isNegative) {
      yield const ValidationIssue(
        code: 'telemetry.negative_sample_elapsed',
        field: 'sample_elapsed',
        message: 'Sample duration cannot be negative.',
      );
    }

    // Comparing invalid durations would produce misleading secondary
    // diagnostics instead of an actionable consistency failure.
    if (!_has_valid_durations(value)) {
      return;
    }

    if (value.sample_elapsed > value.elapsed) {
      yield const ValidationIssue(
        code: 'telemetry.sample_exceeds_elapsed',
        field: 'sample_elapsed',
        message: 'Sample duration cannot exceed execution duration.',
      );
    }
  }

  /// Determines whether [value] contains nonnegative durations.
  static bool _has_valid_durations(ExecutionProgressSnapshot value) {
    return !value.elapsed.isNegative && !value.sample_elapsed.isNegative;
  }
}
