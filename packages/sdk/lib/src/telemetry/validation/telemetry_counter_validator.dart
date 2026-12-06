import '../../validation/validation.dart';

import '../sampling/execution_telemetry_snapshot.dart';

import 'telemetry_validation_facts.dart';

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
/// final source = TelemetrySource();
/// try {
///   source.begin();
///   final snapshot = source.current.execution!;
///   final counter_issues = const TelemetryCounterValidator()
///       .validate(snapshot)
///       .toList(); // returns: List<ValidationIssue>
///   assert(counter_issues.isEmpty);
/// } finally {
///   await source.close();
/// }
/// ```
final class TelemetryCounterValidator
    implements Validator<ExecutionTelemetrySnapshot> {
  /// Creates a stateless observation counter validator.
  const TelemetryCounterValidator();

  /// Evaluates observation counters supplied by [value].
  ///
  /// Reports every negative counter and any independently established
  /// aggregate overflow.
  @override
  Iterable<ValidationIssue> validate(ExecutionTelemetrySnapshot value) sync* {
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

    final entries = TelemetryValidationFacts.observed_entries(value);

    if (entries == null) {
      yield const ValidationIssue(
        code: 'telemetry.entry_count_overflow',
        field: 'observed_entries',
        message: 'The combined entry count is not representable.',
      );

      return;
    }

    if (TelemetryValidationFacts.total_observations(value) == null) {
      yield const ValidationIssue(
        code: 'telemetry.observation_count_overflow',
        field: 'total_observations',
        message: 'The combined observation count is not representable.',
      );
    }
  }
}
