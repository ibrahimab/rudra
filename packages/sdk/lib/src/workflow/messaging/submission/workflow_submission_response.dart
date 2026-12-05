import 'package:rudra_communication/rudra_communication.dart';

import '../../processing/workflow_submission_resolution.dart';

/// Application response to a durable submission resolution query.
///
/// Represents an accessible submission resolution or the absence
/// of a matching submission within the trusted scope.
///
/// Example:
/// ```dart
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// void main() {
///   final receipt = EventSubmissionReceipt(
///     event_id: 'event-001',
///     correlation_id: 'correlation-001',
///   ); // returns: EventSubmissionReceipt
///   final resolution = WorkflowSubmissionResolution(
///     receipt: receipt,
///     state: WorkflowSubmissionState.pending,
///   ); // returns: WorkflowSubmissionResolution
///
///   print(resolution.state); // prints: WorkflowSubmissionState.pending
///
///   final response = WorkflowSubmissionResponse(resolution: resolution);
///   // returns: WorkflowSubmissionResponse
///
///   print(response.resolution?.state); // prints: WorkflowSubmissionState.pending
/// }
/// ```
final class WorkflowSubmissionResponse implements Response {
  /// Creates a submission response containing [resolution].
  ///
  /// A null resolution represents the absence of an accessible
  /// matching submission.
  const WorkflowSubmissionResponse({required this.resolution});

  /// Durable resolution of the requested submission.
  ///
  /// Null indicates that no matching submission is accessible
  /// within the trusted scope.
  ///
  /// A pending submission is represented by a non-null resolution
  /// with its corresponding processing state.
  final WorkflowSubmissionResolution? resolution;
}
