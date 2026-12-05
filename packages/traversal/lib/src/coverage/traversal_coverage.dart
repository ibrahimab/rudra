import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_target_contracts/rudra_target_observation.dart';

import 'traversal_exclusion.dart';

/// Immutable coverage information for an effective traversal scope.
///
/// Complete coverage means the intended scope was traversed
/// under its configured policies without detected inspection
/// failures.
///
/// It does not establish an atomic filesystem snapshot.
///
/// Use the coverage returned when a traversal execution finishes.
///
/// ```dart
/// import 'package:rudra_traversal/rudra_traversal.dart';
///
/// void report_coverage(TraversalCoverage coverage) {
///   print(coverage.is_complete); // prints: whether the supplied coverage is complete
///   print(coverage.issue_count); // prints: the number of recorded inspection issues
///   print(coverage.exclusion_count); // prints: the number of recorded exclusions
/// }
/// ```
final class TraversalCoverage {
  /// Creates an immutable coverage snapshot.
  ///
  /// [finished] identifies normal traversal completion.
  /// [observed_entries] counts successful entry observations.
  /// [enumerated_directories] counts completed directory enumerations.
  /// [issue_counts] and [exclusion_counts] preserve aggregate evidence.
  /// [issue_samples] and [exclusion_samples] supply bounded diagnostics.
  ///
  /// Supplied collections are defensively copied.
  TraversalCoverage({
    required this.finished,
    required this.observed_entries,
    required this.enumerated_directories,
    required Map<TargetInspectionErrorCode, int> issue_counts,
    required Map<TraversalExclusionReason, int> exclusion_counts,
    required Iterable<InspectionIssue> issue_samples,
    required Iterable<TraversalExclusion> exclusion_samples,
  }) : issue_counts = Map.unmodifiable(issue_counts),
       exclusion_counts = Map.unmodifiable(exclusion_counts),
       issue_samples = List.unmodifiable(issue_samples),
       exclusion_samples = List.unmodifiable(exclusion_samples);

  /// Whether traversal reached its normal end.
  final bool finished;

  /// Number of successfully consumed entry observations.
  final int observed_entries;

  /// Number of directory enumerations that reached normal EOF.
  final int enumerated_directories;

  /// Aggregate inspection issue counts by classification.
  final Map<TargetInspectionErrorCode, int> issue_counts;

  /// Aggregate encountered exclusions by reason.
  final Map<TraversalExclusionReason, int> exclusion_counts;

  /// Bounded representative inspection diagnostics.
  final List<InspectionIssue> issue_samples;

  /// Bounded representative expected exclusions.
  final List<TraversalExclusion> exclusion_samples;

  /// Total recorded inspection issues.
  int get issue_count =>
      issue_counts.values.fold(0, (total, count) => total + count);

  /// Total encountered exclusions.
  ///
  /// Does not include unknown descendant counts of branches
  /// that were deliberately not enumerated.
  int get exclusion_count =>
      exclusion_counts.values.fold(0, (total, count) => total + count);

  /// Whether intended coverage completed without detected issues.
  bool get is_complete => finished && issue_count == 0;
}
