import '../../processing/workflow_submission_resolution.dart';

/// Application outcome of a workflow operation.
///
/// Distinguishes operations with a durable submission resolution
/// from conflicting attempts to reuse an idempotency key.
///
/// Operation outcomes remain independent of communication
/// delivery and the currently established workflow.
///
/// A caller can handle a resolved submission separately from conflicting
/// idempotency-key reuse. A receipt’s resolution can still be pending.
///
/// Example:
/// ```dart
/// const WorkflowOperationOutcome outcome = WorkflowOperationIdempotencyConflict();
/// final status = switch (outcome) {
///   WorkflowOperationResolved(:final resolution) => resolution.state.name,
///   WorkflowOperationIdempotencyConflict() => 'idempotency conflict',
/// };
/// assert(status == 'idempotency conflict');
/// ```
sealed class WorkflowOperationOutcome {
  /// Creates a workflow operation outcome.
  const WorkflowOperationOutcome();
}

/// Represents an operation associated with a durable submission.
///
/// The submission may still be pending or may have reached
/// a completed, rejected or quarantined processing state.
///
/// Use the resolution returned for a durably submitted command.
///
/// `resolution` is the durable status returned for a submitted workflow
/// command.
///
/// Example:
/// ```dart
/// final outcome = WorkflowOperationResolved(resolution: resolution);
///
/// print(outcome.resolution.state); // prints: the resolution’s recorded submission state
/// ```
final class WorkflowOperationResolved extends WorkflowOperationOutcome {
  /// Creates an outcome containing the supplied [resolution].
  const WorkflowOperationResolved({required this.resolution});

  /// Durable processing resolution of the accepted submission.
  ///
  /// Completion describes the original operation rather than
  /// the current lifecycle or state of the affected workflow.
  final WorkflowSubmissionResolution resolution;
}

/// Represents conflicting reuse of a durable idempotency key.
///
/// The supplied key belongs to a different logical operation.
/// The original submission remains unchanged and no new
/// submission receipt is established.
///
/// Example:
/// ```dart
/// const outcome = WorkflowOperationIdempotencyConflict();
/// const codec = WorkflowOperationOutcomeCodec();
/// assert(
///   codec.decode(codec.encode(outcome)) is WorkflowOperationIdempotencyConflict,
/// );
/// ```
final class WorkflowOperationIdempotencyConflict
    extends WorkflowOperationOutcome {
  /// Creates an idempotency conflict outcome.
  const WorkflowOperationIdempotencyConflict();
}
