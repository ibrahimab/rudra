import 'package:rudra_validation/rudra_validation.dart';

import '../sampling/execution_progress_snapshot.dart';
import 'progress_validation_facts.dart';

/// Validates independently accumulated observation counters.
///
/// Also verifies that derived observation totals remain representable.
///
/// For example, a negative regular_files count yields
/// telemetry.negative_counter for that field. Derived counts are checked after
/// all four counters have passed their nonnegative checks.
///
/// Example:
/// ```dart
/// final source = ProgressSource();
/// try {
///   source.begin();
///   final snapshot = source.current.execution!;
///   final counter_issues = const ProgressCounterValidator()
///       .validate(snapshot)
///       .toList(); // returns: List<ValidationIssue>
///   assert(counter_issues.isEmpty);
/// } finally {
///   await source.close();
/// }
/// ```
final class ProgressCounterValidator
    implements Validator<ExecutionProgressSnapshot> {
  /// Creates a stateless observation counter validator.
  const ProgressCounterValidator();

  /// Evaluates observation counters supplied by [value].
  ///
  /// Reports every negative counter and any independently established
  /// aggregate overflow.
  @override
  Iterable<ValidationIssue> validate(ExecutionProgressSnapshot value) sync* {
    final counters = {
      'regular_files': value.regular_files,
      'directories': value.directories,
      'other_entries': value.other_entries,
      'inspection_issues': value.inspection_issues,
    };

    for (final counter in counters.entries) {
      if (counter.value < 0) {
        yield ValidationIssue(
          code: 'telemetry.negative_counter',
          field: counter.key,
          message: '${counter.key} cannot be negative.',
        );
      }
    }

    // Negative inputs have already received precise diagnostics.
    // Avoid reporting their unavailable derived totals as overflow.
    if (counters.values.any((count) => count < 0)) {
      return;
    }

    final entries = ProgressValidationFacts.observed_entries(value);

    if (entries == null) {
      yield const ValidationIssue(
        code: 'telemetry.entry_count_overflow',
        field: 'observed_entries',
        message: 'The combined entry count is not representable.',
      );

      return;
    }

    if (ProgressValidationFacts.total_observations(value) == null) {
      yield const ValidationIssue(
        code: 'telemetry.observation_count_overflow',
        field: 'total_observations',
        message: 'The combined observation count is not representable.',
      );
    }
  }
}
