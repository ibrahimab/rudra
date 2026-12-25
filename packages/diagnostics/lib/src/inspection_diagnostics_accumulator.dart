import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_target_contracts/rudra_target_observation.dart';

import 'inspection_diagnostic.dart';

/// Incrementally aggregates unsuccessful filesystem observations.
///
/// Every distinct error category, operation and exact path combination
/// owns one retained aggregate. Repeated failures increase its count.
///
/// Retention grows with distinct diagnostic identities rather than
/// total observations. Successful entries are not retained.
///
/// Example:
/// ```dart
/// final accumulator = InspectionDiagnosticsAccumulator();
/// final observation = FilesystemObservation.failure(
///   InspectionIssue(
///     code: TargetInspectionErrorCode.permissionDenied,
///     operation: TargetInspectionOperation.inspect,
///     path: TargetPath('/private'),
///     message: 'Permission denied.',
///   ),
/// );
///
/// accumulator.consume(observation);
///
/// final records = accumulator.capture(); // returns: List<InspectionDiagnostic>
/// assert(records.length == 1);
/// assert(records.single.count == 1);
/// ```
final class InspectionDiagnosticsAccumulator {
  /// Creates an empty diagnostic accumulator.
  ///
  /// [maximum_locations] limits retained distinct locations when supplied.
  /// The total still counts every failure. Throws [ArgumentError] for a
  /// negative bound.
  InspectionDiagnosticsAccumulator({int? maximum_locations = default_limit})
    : _maximum_locations = maximum_locations {
    if (maximum_locations != null && maximum_locations < 0) {
      throw ArgumentError.value(maximum_locations, 'maximum_locations');
    }
  }

  /// Default distinct location budget. Explicit null opts into full retention.
  static const default_limit = 256;

  /// Optional bound on distinct retained diagnostic identities.
  final int? _maximum_locations;

  /// Retained aggregates indexed by category, operation and exact path.
  final Map<
    (TargetInspectionErrorCode, TargetInspectionOperation, String),
    InspectionDiagnostic
  >
  _records = {};

  /// Total number of consumed failure occurrences.
  int _count = 0;
  int _omitted = 0;

  /// Occurrences for which a new location could not be retained.
  int get omitted => _omitted;

  /// Exact number of consumed unsuccessful inspection observations.
  int get count => _count;

  /// Consumes [observation] without retaining successful entries.
  ///
  /// Returns true when diagnostic measurements changed, or false
  /// when the observation represents a successful inspection.
  ///
  /// Throws [RangeError] when the total count would overflow.
  /// A rejected observation does not modify existing diagnostics.
  bool consume(FilesystemObservation observation) {
    final issue = observation.issue;

    if (issue == null) {
      return false;
    }

    return consume_issue(issue);
  }

  /// Aggregates [issue] directly. Returns true even when the location cap
  /// permits only the total to advance.
  bool consume_issue(InspectionIssue issue) {
    final next_count = _count + 1;

    // Reject overflow before modifying either the aggregate record
    // or the execution-wide diagnostic count.
    if (next_count <= _count) {
      throw RangeError('Inspection diagnostic count overflowed.');
    }

    final key = (issue.code, issue.operation, issue.path.value);

    final previous = _records[key];

    final maximum = _maximum_locations;
    // Keep repeating evidence for retained locations after reaching the cap.
    if (previous == null && maximum != null && _records.length >= maximum) {
      _count = next_count;
      _omitted++;
      return true;
    }

    // Replace immutable records rather than mutating values retained
    // by previously published snapshots.
    _records[key] = InspectionDiagnostic(
      issue: previous?.issue ?? issue,
      count: (previous?.count ?? 0) + 1,
    );

    _count = next_count;

    return true;
  }

  /// Returns an immutable capture of all established diagnostic records.
  ///
  /// Subsequent consumption cannot modify the returned collection
  /// or its retained records.
  List<InspectionDiagnostic> capture() {
    return List<InspectionDiagnostic>.unmodifiable(_records.values);
  }
}
