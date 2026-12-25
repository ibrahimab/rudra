import 'package:rudra_validation/rudra_validation.dart';

import '../sampling/execution_progress_snapshot.dart';
import 'progress_validation_facts.dart';

/// Validates the relationship between observations and their latest path.
///
/// An execution that consumed only a permission-denied issue still has a latest
/// path. An execution with no successes or issues must use null.
///
/// Example:
/// ```dart
/// final source = ProgressSource();
/// try {
///   source.begin();
///   final snapshot = source.current.execution!;
///   final path_issues = const ProgressObservationPathValidator()
///       .validate(snapshot)
///       .toList(); // returns: List<ValidationIssue>
///   assert(path_issues.isEmpty);
/// } finally {
///   await source.close();
/// }
/// ```
final class ProgressObservationPathValidator
    implements Validator<ExecutionProgressSnapshot> {
  /// Creates a stateless latest-path validator.
  const ProgressObservationPathValidator();

  /// Evaluates the latest observation path supplied by [value].
  ///
  /// An empty execution must not contain a path. Every execution with
  /// consumed observations must retain its latest observed path.
  @override
  Iterable<ValidationIssue> validate(ExecutionProgressSnapshot value) sync* {
    final total = ProgressValidationFacts.total_observations(value);

    // The presence of observations cannot be established reliably
    // when the underlying counters are invalid.
    if (total == null) {
      return;
    }

    if (total == 0 && value.latest_path != null) {
      yield const ValidationIssue(
        code: 'telemetry.path_without_observations',
        field: 'latest_path',
        message: 'An empty execution cannot have an observed path.',
      );
    }

    if (total > 0 && value.latest_path == null) {
      yield const ValidationIssue(
        code: 'telemetry.missing_latest_path',
        field: 'latest_path',
        message: 'Consumed observations require a latest observed path.',
      );
    }
  }
}
