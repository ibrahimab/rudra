import 'package:rudra_target_contracts/rudra_target_observation.dart';

/// Aggregates repeated inspection failures at one exact affected path.
///
/// The original issue preserves the first observed diagnostic message,
/// category, operation and native path spelling. Occurrences are counted
/// independently, even when they concern the same filesystem object.
///
/// Example:
/// ```dart
/// final diagnostic = InspectionDiagnostic(
///   issue: InspectionIssue(
///     code: TargetInspectionErrorCode.permissionDenied,
///     operation: TargetInspectionOperation.inspect,
///     path: TargetPath('/workspace/private'),
///     message: 'Permission denied.',
///   ),
///   count: 12,
/// );
///
/// assert(diagnostic.count == 12);
/// ```
final class InspectionDiagnostic {
  /// Creates an aggregate of [count] matching occurrences of [issue].
  ///
  /// Throws [ArgumentError] when the count is not positive.
  InspectionDiagnostic({required this.issue, required this.count}) {
    if (count <= 0) {
      throw ArgumentError.value(
        count,
        'count',
        'Diagnostic count must be positive.',
      );
    }
  }

  /// First observed inspection issue associated with this aggregate.
  final InspectionIssue issue;

  /// Exact positive number of matching inspection failures.
  final int count;
}
