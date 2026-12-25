import 'package:rudra_validation/rudra_validation.dart';

import '../sampling/execution_progress_snapshot.dart';

/// Validates logical byte measurements and regular-file size coverage.
///
/// One file with unknown size and zero logical bytes is valid. The same file
/// with a positive aggregate yields
/// telemetry.logical_bytes_without_known_sizes.
///
/// Example:
/// ```dart
/// final source = ProgressSource();
/// try {
///   source.begin();
///   final snapshot = source.current.execution!;
///   final size_issues = const ProgressLogicalSizeValidator()
///       .validate(snapshot)
///       .toList(); // returns: List<ValidationIssue>
///   assert(size_issues.isEmpty);
/// } finally {
///   await source.close();
/// }
/// ```
final class ProgressLogicalSizeValidator
    implements Validator<ExecutionProgressSnapshot> {
  /// Creates a stateless logical size validator.
  const ProgressLogicalSizeValidator();

  /// Evaluates logical byte and size-availability measurements in [value].
  ///
  /// Independent invalid fields are reported together. Cross-field
  /// consistency is evaluated only when its required inputs are valid.
  @override
  Iterable<ValidationIssue> validate(ExecutionProgressSnapshot value) sync* {
    if (value.logical_bytes < 0) {
      yield const ValidationIssue(
        code: 'telemetry.negative_logical_bytes',
        field: 'logical_bytes',
        message: 'Observed logical bytes cannot be negative.',
      );
    }

    if (value.missing_logical_sizes < 0) {
      yield const ValidationIssue(
        code: 'telemetry.negative_missing_sizes',
        field: 'missing_logical_sizes',
        message: 'The missing logical size count cannot be negative.',
      );
    }

    // Coverage relationships are meaningful only when the underlying
    // regular-file and missing-size counters are nonnegative.
    if (!_has_valid_size_counters(value)) {
      return;
    }

    if (value.missing_logical_sizes > value.regular_files) {
      yield const ValidationIssue(
        code: 'telemetry.missing_sizes_exceed_files',
        field: 'missing_logical_sizes',
        message: 'Missing logical sizes cannot exceed the regular-file count.',
      );

      return;
    }

    // Zero known sizes permits zero accumulated bytes, but cannot
    // establish a positive aggregate.
    if (value.known_logical_sizes == 0 && value.logical_bytes > 0) {
      yield const ValidationIssue(
        code: 'telemetry.logical_bytes_without_known_sizes',
        field: 'logical_bytes',
        message: 'Positive logical bytes require known regular-file sizes.',
      );
    }
  }

  /// Determines whether [value] establishes nonnegative size counters.
  ///
  /// Returns false when cross-field size calculations are unsuitable.
  static bool _has_valid_size_counters(ExecutionProgressSnapshot value) {
    return value.regular_files >= 0 && value.missing_logical_sizes >= 0;
  }
}
