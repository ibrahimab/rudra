import 'workflow_event.dart';

/// Explicit request to stop an existing active workflow.
///
/// The workflow identifier binds the request to a specific
/// established workflow, preventing a stale request from
/// stopping a different workflow.
///
/// This command does not establish a terminal outcome.
/// Trusted SDK processing must validate and commit that
/// outcome before the workflow can be considered ended.
///
/// ```dart
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// void main() {
///   final event = WorkflowStopEvent(workflow_id: 'workflow-1'); // returns: WorkflowStopEvent
///   assert(event.event_type == WorkflowStopEvent.type_id); // expected: true
/// }
/// ```
final class WorkflowStopEvent implements WorkflowCommandEvent {
  /// Creates a workflow-stop request.
  ///
  /// Throws [ArgumentError] if [workflow_id] is blank.
  WorkflowStopEvent({required this.workflow_id}) {
    if (workflow_id.trim().isEmpty) {
      throw ArgumentError.value(
        workflow_id,
        'workflow_id',
        'The workflow identifier must not be blank.',
      );
    }
  }

  /// Stable semantic event type.
  static const String type_id = 'workflow.stop';

  /// Stable event type used by workflow registration and serialization.
  @override
  String get event_type => type_id;

  /// Identifier of the workflow to stop.
  final String workflow_id;
}
