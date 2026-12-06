import '../workflow_identity.dart';

/// One committed event from the authoritative workflow journal.
///
/// Sequence is database-global and need not be contiguous
/// within a single workflow. Version is workflow-local and
/// must advance exactly once for every committed event.
///
/// The payload remains encoded until the SDK reader decodes
/// it using its configured WorkflowRuntime.
///
/// During restoration, replay an entry at its recorded workflow version and
/// check that versions form the expected order.
///
/// The journal's sequence orders committed entries globally. This End outcome
/// is the second committed version of its workflow.
///
/// Example:
/// ```dart
/// final outcome = WorkflowEndedEvent(workflow_id: 'workflow-1');
/// final entry = WorkflowJournalEntry(
///   sequence: 12,
///   event_id: 'event-12',
///   workflow_id: outcome.workflow_id,
///   version: 2,
///   event_type: outcome.event_type,
///   payload_json: WorkflowEventCodec.standard().encode(outcome),
/// );
/// ```
final class WorkflowJournalEntry {
  /// Creates an immutable committed journal entry.
  const WorkflowJournalEntry({
    required this.sequence,
    required this.event_id,
    required this.workflow_id,
    required this.version,
    required this.event_type,
    required this.payload_json,
  });

  /// Database-global insertion sequence.
  final int sequence;

  /// Unique persisted event identifier.
  final String event_id;

  /// Workflow owning this event.
  final String workflow_id;

  /// Workflow-local version produced by the event.
  final int version;

  /// Stable domain event type identifier.
  final String event_type;

  /// Versioned serialized event payload.
  final String payload_json;
}

/// Consistent persisted snapshot for one unfinished workflow.
///
/// The projection is used to locate the workflow and verify
/// its ownership. Its contents are not authoritative until
/// checked against the committed journal.
///
/// Implementations must read the projection and journal from
/// one consistent database snapshot.
///
/// Construction performs no validation or persistence I/O.
///
/// A restored unfinished projection is compared with the state reconstructed
/// from that workflow’s committed outcomes.
///
/// Example:
/// ```dart
/// final evidence = WorkflowRestorationEvidence(projected: null, other_histories: []);
/// final projected = evidence.projected;
/// assert(projected == null);
/// ```
final class WorkflowHistorySnapshot {
  /// Creates an immutable history snapshot.
  WorkflowHistorySnapshot({
    required this.projected_identity,
    required this.projected_version,
    required Iterable<WorkflowJournalEntry> journal,
  }) : journal = List<WorkflowJournalEntry>.unmodifiable(journal);

  /// Identity and bindings recorded in the unfinished projection.
  final WorkflowIdentity projected_identity;

  /// Version recorded in the unfinished projection.
  final int projected_version;

  /// Committed events in ascending workflow-version order.
  final List<WorkflowJournalEntry> journal;
}

/// Complete committed history belonging to one workflow.
///
/// The journal may represent an active, terminal, or
/// inconsistent workflow. Its lifecycle is determined only
/// by replaying events through the SDK state machine.
///
/// When restoring one workflow, use its entire committed sequence to establish
/// the original immutable binding and current phase.
///
/// `state` is the workflow snapshot and `journal_entries` are its committed
/// entries read from persistence in version order.
///
/// Example:
/// ```dart
/// final journal = WorkflowHistoryJournal(
///   workflow_id: state.identity.workflow_id,
///   journal: journal_entries,
/// );
/// final last_version = journal.journal.lastOrNull?.version;
/// ```
final class WorkflowHistoryJournal {
  /// Creates an immutable journal snapshot.
  WorkflowHistoryJournal({
    required this.workflow_id,
    required Iterable<WorkflowJournalEntry> journal,
  }) : journal = List<WorkflowJournalEntry>.unmodifiable(journal);

  /// Workflow identifier associated with the journal.
  final String workflow_id;

  /// Committed events in ascending workflow-version order.
  final List<WorkflowJournalEntry> journal;
}

/// Consistent persisted evidence for workflow restoration.
///
/// [projected] identifies the unfinished workflow currently
/// reserved for the requested OS user, if one exists.
///
/// [other_histories] contains the remaining histories located
/// through authoritative, committed workflow-owner evidence.
///
/// Implementations must include the requesting user's histories
/// even when their unfinished projection has been deleted or
/// assigned to another OS user.
///
/// Unrelated users' histories must not be returned merely to
/// check for missing projections.
///
/// All data originates from one consistent persistence snapshot.
/// This contract is for trusted composition, not direct frontend
/// consumption.
///
/// The store does not reconstruct lifecycle state.
///
/// The state reader uses the owner’s unfinished projection and relevant journal
/// evidence together to distinguish empty state from an invalid projection.
///
/// The history store returns evidence for one owner. A new owner has neither
/// a projection nor another journal to reconcile.
///
/// Example:
/// ```dart
/// final evidence = WorkflowRestorationEvidence(projected: null, other_histories: []);
/// assert(evidence.projected == null && evidence.other_histories.isEmpty);
/// ```
final class WorkflowRestorationEvidence {
  /// Creates immutable restoration evidence.
  WorkflowRestorationEvidence({
    required this.projected,
    required Iterable<WorkflowHistoryJournal> other_histories,
  }) : other_histories = List<WorkflowHistoryJournal>.unmodifiable(
         other_histories,
       );

  /// User's projected unfinished workflow, if present.
  final WorkflowHistorySnapshot? projected;

  /// Other committed histories requiring integrity inspection.
  final List<WorkflowHistoryJournal> other_histories;
}

/// Read-only persistence contract for workflow restoration.
///
/// A trusted persistence implementation returns all relevant
/// journal evidence from one consistent snapshot.
///
/// The SDK determines lifecycle state and detects an active
/// workflow missing its expected ownership projection.
///
/// Implementations must not process commands, commit events,
/// repair projections, or perform filesystem operations.
///
/// The identity is supplied by trusted application composition.
/// Submission scopes are not authenticated OS-user identities.
///
/// A persistence adapter returns owner-scoped consistent restoration evidence
/// so portable SDK replay can validate it.
///
/// `history` is the WorkflowHistoryStore supplied by persistence and
/// `owner_id` is the trusted host identity.
///
/// Example:
/// ```dart
/// final evidence = await history.load_restoration_evidence(os_user_id: owner_id);
/// // returns: WorkflowRestorationEvidence
/// final claimed_version = evidence.projected?.projected_version;
/// ```
abstract interface class WorkflowHistoryStore {
  /// Loads consistent restoration evidence for [os_user_id].
  ///
  /// Returns evidence even when the unfinished projection is absent.
  ///
  /// Owner-indexed histories must remain discoverable when their
  /// derived unfinished projection is missing or incorrect.
  Future<WorkflowRestorationEvidence> load_restoration_evidence({
    required String os_user_id,
  });
}
