import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_target_contracts/rudra_target_observation.dart';

import 'traversal_coverage.dart';
import 'traversal_exclusion.dart';

/// Accumulates operation-local filesystem traversal coverage.
///
/// Aggregate counts are preserved independently of retained
/// representative diagnostics.
///
/// Example:
/// ```dart
/// import 'package:rudra_traversal/src/coverage/traversal_coverage_accumulator.dart';
///
/// void main() {
///   final accumulator = TraversalCoverageAccumulator(8);
///   // returns: TraversalCoverageAccumulator
///
///   accumulator.observe();
///
///   final coverage = accumulator.snapshot(finished: true); // returns: TraversalCoverage
///   assert(coverage.observed_entries == 1); // expected: true
/// }
/// ```
final class TraversalCoverageAccumulator {
  /// Creates a coverage accumulator.
  ///
  /// [sample_limit] bounds retained samples independently
  /// for inspection issues and expected exclusions.
  ///
  /// Throws [ArgumentError] when the limit is negative.
  TraversalCoverageAccumulator(this.sample_limit) {
    if (sample_limit < 0) {
      throw ArgumentError('Invalid diagnostic sample limit.');
    }
  }

  /// Maximum retained samples per diagnostic category.
  final int sample_limit;

  /// Number of successfully consumed entry observations.
  int _observed_entries = 0;

  /// Number of directory enumerations that reached EOF.
  int _enumerated_directories = 0;

  /// Aggregate counts of typed inspection failures.
  final Map<TargetInspectionErrorCode, int> _issue_counts = {};

  /// Aggregate counts of expected exclusions.
  final Map<TraversalExclusionReason, int> _exclusion_counts = {};

  /// Retained representative inspection diagnostics.
  final List<InspectionIssue> _issues = [];

  /// Retained representative expected exclusions.
  final List<TraversalExclusion> _exclusions = [];

  /// Records a successfully consumed entry observation.
  void observe() {
    _observed_entries++;
  }

  /// Records a directory enumeration that reached normal EOF.
  void complete_directory() {
    _enumerated_directories++;
  }

  /// Records [issue] while respecting the retained sample limit.
  void issue(InspectionIssue issue) {
    _issue_counts.update(issue.code, (count) => count + 1, ifAbsent: () => 1);

    if (_issues.length < sample_limit) {
      _issues.add(issue);
    }
  }

  /// Records [exclusion] without exceeding the sample limit.
  void exclude(TraversalExclusion exclusion) {
    _exclusion_counts.update(
      exclusion.reason,
      (count) => count + 1,
      ifAbsent: () => 1,
    );

    if (_exclusions.length < sample_limit) {
      _exclusions.add(exclusion);
    }
  }

  /// Returns an immutable snapshot for the execution status.
  ///
  /// [finished] indicates whether the traversal reached its
  /// normal end rather than being cancelled.
  TraversalCoverage snapshot({required bool finished}) {
    return TraversalCoverage(
      finished: finished,
      observed_entries: _observed_entries,
      enumerated_directories: _enumerated_directories,
      issue_counts: _issue_counts,
      exclusion_counts: _exclusion_counts,
      issue_samples: _issues,
      exclusion_samples: _exclusions,
    );
  }
}
