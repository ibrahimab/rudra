import 'workflow_event.dart';

/// Confirms that an established workflow has ended.
///
/// This is a terminal outcome, not a request to cancel, purge,
/// or otherwise mutate filesystem content.
///
/// The state machine verifies that [workflow_id] identifies
/// the currently active workflow.
///
/// Future lifecycle rules will determine whether outstanding
/// operations permit a workflow to reach a terminal state.
///
/// The state machine applies a committed end event to the matching active
/// workflow, making its lifecycle terminal.
///
/// Example:
/// ```dart
/// final identity = WorkflowIdentity(
///   workflow_id: 'workflow-1',
///   os_user_id: 'user-1',
///   target_id: 'local-macos',
///   root: TargetPath('/workspace'),
/// );
/// final active = WorkflowStateMachine().transition(
///   state: null,
///   event: WorkflowStartedEvent(identity: identity),
/// ); // returns: WorkflowSnapshot
/// final ended = WorkflowEndedEvent(workflow_id: active.identity.workflow_id);
/// final terminal = WorkflowStateMachine().transition(state: active, event: ended);
/// // returns: WorkflowSnapshot
/// assert(terminal.is_terminal);
/// ```
final class WorkflowEndedEvent implements WorkflowOutcomeEvent {
  /// Creates a confirmed workflow-ended outcome.
  ///
  /// Throws [ArgumentError] if [workflow_id] is blank.
  WorkflowEndedEvent({required this.workflow_id}) {
    if (workflow_id.trim().isEmpty) {
      throw ArgumentError.value(
        workflow_id,
        'workflow_id',
        'The workflow identifier must not be blank.',
      );
    }
  }

  /// Stable semantic event type.
  static const String type_id = 'workflow.ended';

  /// Stable event type used by workflow registration and serialization.
  @override
  String get event_type => type_id;

  /// Identifier of the workflow that ended.
  final String workflow_id;
}
