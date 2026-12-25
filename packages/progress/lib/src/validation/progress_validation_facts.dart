import '../sampling/execution_progress_snapshot.dart';

/// Derives arithmetic facts used by independent progress validators.
///
/// These calculations deliberately accept invalid candidate snapshots.
/// Unavailable facts are represented as null rather than fabricated values.
///
/// Example:
/// ```dart
/// assert(ProgressValidationFacts.nonnegative_sum([2, 3]) == 5);
/// assert(ProgressValidationFacts.nonnegative_sum([2, -1]) == null);
/// ```
abstract final class ProgressValidationFacts {
  /// Returns the sum of [values] when all values are nonnegative
  /// and their aggregate is representable.
  ///
  /// Returns null for a negative input or integer overflow.
  static int? nonnegative_sum(Iterable<int> values) {
    var total = 0;

    for (final value in values) {
      // A negative counter cannot contribute to a valid observation total.
      if (value < 0) {
        return null;
      }

      final next = total + value;

      // Adding nonnegative values cannot decrease their mathematical sum.
      // A decrease indicates native integer wraparound.
      if (next < total) {
        return null;
      }

      total = next;
    }

    return total;
  }

  /// Derives the successful entry count from [snapshot].
  ///
  /// Returns null when its underlying counters cannot establish a valid sum.
  static int? observed_entries(ExecutionProgressSnapshot snapshot) {
    return nonnegative_sum([
      snapshot.regular_files,
      snapshot.directories,
      snapshot.other_entries,
    ]);
  }

  /// Derives the combined entry and inspection issue count.
  ///
  /// Returns null when [snapshot] contains invalid observation counters.
  static int? total_observations(ExecutionProgressSnapshot snapshot) {
    final entries = observed_entries(snapshot);

    if (entries == null) {
      return null;
    }

    return nonnegative_sum([entries, snapshot.inspection_issues]);
  }
}
