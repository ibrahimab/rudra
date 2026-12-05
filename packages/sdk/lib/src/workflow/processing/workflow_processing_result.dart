import '../event_submission_receipt.dart';
import 'workflow_processing_models.dart';
import 'workflow_submission_resolution.dart';
import 'workflow_quarantine.dart';

/// Result of attempting to process one pending workflow command.
///
/// Normal processing outcomes are represented as values.
/// Unexpected processing or persistence failures still throw.
///
/// This is an immediate operation result, not the durable
/// submission status queried by frontends after reconnection.
///
/// Example
///
/// An independent processor invocation can produce idle, committed, rejected or
/// quarantined evidence according to what it observed and persisted.
sealed class WorkflowProcessingResult {
  /// Creates a processing result.
  const WorkflowProcessingResult();
}

/// No pending command was available for processing.
///
/// Example
///
/// The processing loop can stop draining when there is currently no pending
/// command to process.
final class WorkflowProcessingIdle extends WorkflowProcessingResult {
  /// Creates an idle processing result.
  const WorkflowProcessingIdle();
}

/// A workflow processing plan was successfully committed.
///
/// Example
///
/// After persistence succeeds, callers can use its outcome evidence to explain
/// what changed.
final class WorkflowProcessingCommitted extends WorkflowProcessingResult {
  /// Creates a result after authoritative commitment succeeds.
  const WorkflowProcessingCommitted({required this.plan});

  /// Validated plan whose changes were committed.
  final WorkflowProcessingPlan plan;
}

/// A business rejection was successfully persisted.
///
/// Example
///
/// A valid submission with a business-rule conflict remains available as a
/// durable rejection without appending a successful domain outcome.
final class WorkflowProcessingRejected extends WorkflowProcessingResult {
  /// Creates a result after rejection persistence succeeds.
  const WorkflowProcessingRejected({required this.receipt, required this.code});

  /// Original accepted command's receipt.
  final EventSubmissionReceipt receipt;

  /// Durable business rejection classification.
  final WorkflowRejectionCode code;
}

/// An unreadable accepted command was durably quarantined.
///
/// This result is returned only after quarantine persistence
/// succeeds. It does not represent a business rejection or
/// a successfully established workflow.
///
/// Frontends should query [WorkflowSubmissionStatusReader]
/// for authoritative status after reconnecting.
///
/// Example
///
/// A corrupt accepted inbox row is isolated with diagnostics and cannot
/// continue through normal command handling.
final class WorkflowProcessingQuarantined extends WorkflowProcessingResult {
  /// Creates the result of a committed quarantine operation.
  const WorkflowProcessingQuarantined({
    required this.receipt,
    required this.code,
  });

  /// Receipt of the preserved, unreadable submission.
  final EventSubmissionReceipt receipt;

  /// Stable reason for quarantine.
  final WorkflowQuarantineCode code;
}
