/// Stable reasons why a workflow proposal cannot be committed.
///
/// If another transaction has changed the unfinished-owner projection, the
/// commit error gives the processor a stable category for the conflict.
enum WorkflowCommitErrorCode {
  /// The accepted submission is no longer pending or has changed.
  stale_submission,

  /// An OS user already owns an unfinished workflow.
  ownership_conflict,

  /// A stop request no longer has an active workflow.
  workflow_not_active,

  /// A stop request targets a different active workflow.
  workflow_id_mismatch,

  /// The processing proposal violates the commit contract.
  invalid_plan,
}

/// A typed failure of authoritative workflow commitment.
///
/// These failures do not imply that a partial transaction
/// was committed. The persistence adapter must roll back
/// all writes when commitment fails.
///
/// A processing proposal can fail to commit after concurrent state change.
/// Report the typed failure without treating the proposed outcome as durable.
///
/// `committer` is the persistence adapter and `plan` is the proposed
/// WorkflowProcessingPlan. A commit can reject a plan that became stale.
///
/// Example:
/// ```dart
/// try {
///   await committer.commit(plan);
/// } on WorkflowCommitException catch (error) {
///   final conflict = error.code == WorkflowCommitErrorCode.ownership_conflict;
///   rethrow;
/// }
/// ```
final class WorkflowCommitException implements Exception {
  /// Creates a classified commitment failure.
  const WorkflowCommitException({required this.code, required this.message});

  /// Stable machine-readable failure classification.
  final WorkflowCommitErrorCode code;

  /// Diagnostic explanation.
  final String message;

  /// Formats the commit rejection code and its diagnostic message.
  @override
  String toString() => 'WorkflowCommitException(code: ${code.name}): $message';
}
