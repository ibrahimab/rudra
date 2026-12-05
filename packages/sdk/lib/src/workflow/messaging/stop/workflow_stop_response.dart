import 'package:rudra_communication/rudra_communication.dart';

import '../../application/outcomes/workflow_operation_outcome.dart';

/// Application response to a workflow termination request.
///
/// Describes the requested operation independently of any
/// subsequently established workflow.
///
/// Example:
/// ```dart
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// void main() {
///   final receipt = EventSubmissionReceipt(
///     event_id: 'event-001',
///     correlation_id: 'correlation-001',
///   );
///   final resolution = WorkflowSubmissionResolution(
///     receipt: receipt,
///     state: WorkflowSubmissionState.pending,
///   );
///
///   print(resolution.state);
///
///   final response = WorkflowStopResponse(
///     outcome: WorkflowOperationResolved(resolution: resolution),
///   );
/// }
/// ```
final class WorkflowStopResponse implements Response {
  /// Creates a Stop response containing [outcome].
  const WorkflowStopResponse({required this.outcome});

  /// Durable submission resolution or idempotency conflict
  /// associated with the requested termination operation.
  final WorkflowOperationOutcome outcome;
}
