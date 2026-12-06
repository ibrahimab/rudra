import 'workflow_processing_models.dart';

/// Atomic persistence boundary for validated workflow changes.
///
/// Implementations must commit the following together:
///
/// - New authoritative workflow events.
/// - Unfinished-workflow ownership changes.
/// - Completion of the accepted submission.
///
/// The transaction must reject stale submissions, version
/// conflicts, and conflicting workflow ownership.
///
/// Failure must not partially commit a workflow.
///
/// The processor passes a validated plan to an adapter that commits the journal
/// outcome, submission resolution and projection consistently.
///
/// Use the trusted persistence `committer` and the `plan` produced after
/// validation and projection of the accepted workflow command.
///
/// Example:
/// ```dart
/// await committer.commit(plan);
/// final committed_version = plan.resulting_state.version;
/// ```
abstract interface class WorkflowCommitter {
  /// Atomically commits a validated processing proposal.
  ///
  /// Returns only after the transaction has committed.
  Future<void> commit(WorkflowProcessingPlan plan);
}
