import 'package:rudra_target_contracts/rudra_target_contracts.dart';

/// Classification of a pruning validation, execution or recovery issue.
enum PruneIssue {
  /// Candidate evidence was incomplete or current inspection failed.
  unverifiable,

  /// The approved path or relevant filesystem evidence changed.
  changed,

  /// A symbolic link occupied the leaf or an intermediate component.
  symbolic_link,

  /// The selected entry was missing at revalidation.
  missing,

  /// The adapter reported a definite access denial.
  permission_denied,

  /// The adapter cannot enforce identity-bound removal on this target.
  safeguard_unavailable,

  /// A native failure was established without removal.
  removal_failed,

  /// Rudra could not establish the result of an admitted operation.
  interrupted,
}

/// Per-file status in a durable pruning execution.
enum PruneFileStatus {
  /// Confirmed as part of the selection. No operation was admitted.
  unattempted,

  /// Validation or the operation-boundary safeguard prevented removal.
  blocked,

  /// A durable intention exists and the native result is not yet committed.
  attempting,

  /// The adapter confirmed removal of the approved directory entry.
  removed,

  /// The adapter confirmed failure without removal.
  failed,

  /// The effect of an admitted operation could not be established.
  uncertain,
}

/// Request rejection before the requested application transition occurs.
enum PruneRejection {
  /// The host does not supply the pruning capability.
  unavailable,

  /// The selection is outside the configured target or input contract.
  invalid_selection,

  /// The review is missing, obsolete, failed validation or already consumed.
  invalid_review,

  /// The host is currently executing or reconciling another operation.
  busy,
}

/// Identifies an expected rejection of a connected pruning request.
///
/// Example:
/// ```dart
/// const error = PruneRequestException(PruneRejection.invalid_review);
/// assert(error.reason == PruneRejection.invalid_review);
/// ```
final class PruneRequestException implements Exception {
  /// Creates an exception preserving the typed rejection [reason].
  const PruneRequestException(this.reason);

  /// Reason the application declined the requested transition.
  final PruneRejection reason;

  /// Provides a diagnostic suitable for presentation.
  @override
  String toString() => 'Prune request rejected (${reason.name}).';
}

/// Immutable explicit selection of individually observed regular files.
///
/// Candidates are never expanded. Their paths and metadata are historical
/// evidence. Review and execution use the configured target's path semantics.
///
/// Example:
/// ```dart
/// final selected = PruneSelection(target_id: 'local', files: [
///   FilesystemEntry(
///     path: TargetPath('/workspace/example'),
///     kind: FilesystemEntryKind.regularFile,
///     metadata: FilesystemMetadata(logical_size_bytes: 4096),
///   ),
/// ]);
/// assert(selected.files.length == 1);
/// ```
final class PruneSelection {
  /// Copies [files] and binds them to [target_id].
  ///
  /// Throws [ArgumentError] for an empty or oversized selection, non-regular
  /// files or duplicate path spellings. Required evidence is checked at review.
  PruneSelection({
    required this.target_id,
    required Iterable<FilesystemEntry> files,
  }) : files = List.unmodifiable(files.take(maximum_files + 1)) {
    if (target_id.isEmpty ||
        this.files.isEmpty ||
        this.files.length > maximum_files ||
        this.files.any(
          (file) => file.kind != FilesystemEntryKind.regularFile,
        ) ||
        this.files.map((file) => file.path.value).toSet().length !=
            this.files.length) {
      throw ArgumentError(
        'Pruning requires a bounded, unique regular-file selection.',
      );
    }
  }

  /// Maximum number of entries admitted to one review and execution.
  static const maximum_files = 32;

  /// Stable configured target from which the historical evidence originated.
  final String target_id;

  /// Complete selection in explicit review and execution order.
  final List<FilesystemEntry> files;
}

/// Current inspection evidence or a reason verification could not complete.
///
/// Example:
/// ```dart
/// const check = PruneCheck(issue: PruneIssue.missing);
/// assert(check.current == null);
/// ```
final class PruneCheck {
  /// Captures a [current] observation, [issue], or both when evidence changed.
  const PruneCheck({this.current, this.issue});

  /// Current facts observed for the selected path, if obtainable.
  final FilesystemEntry? current;

  /// Established verification issue, if any.
  final PruneIssue? issue;
}

/// Authority's immutable, session-bound presentation of the complete set.
///
/// A review is eligible for explicit confirmation only when every file passed
/// review. Confirmation applies to this review identity exactly once.
///
/// Example:
/// ```dart
/// // sdk is authenticated and selection contains explicitly marked files.
/// final review = await sdk.pruning.review(selection);
/// assert(review.checks.length == review.selection.files.length);
/// ```
final class PruneReview {
  /// Copies ordered validation checks for the corresponding [selection].
  ///
  /// Throws [ArgumentError] when the checks do not cover the complete selection.
  PruneReview({
    required this.id,
    required this.selection,
    required Iterable<PruneCheck> checks,
  }) : checks = List.unmodifiable(checks) {
    if (this.checks.length != selection.files.length) {
      throw ArgumentError('Prune review requires a check for every file.');
    }
  }

  /// Host-issued identity used to confirm this selection.
  final String id;

  /// Complete immutable set bound to [id].
  final PruneSelection selection;

  /// Current observations and issues in selection order.
  final List<PruneCheck> checks;

  /// Whether review established that every file matches its selected evidence.
  bool get can_confirm =>
      checks.every((check) => check.issue == null && check.current != null);
}

/// Observation and recorded state of an individual selected file.
///
/// Example:
/// ```dart
/// const result = PruneFileOutcome(
///   status: PruneFileStatus.blocked, issue: PruneIssue.safeguard_unavailable,
/// );
/// assert(result.status != PruneFileStatus.removed);
/// ```
final class PruneFileOutcome {
  /// Creates a per-file outcome with optional verification [issue] and [evidence].
  const PruneFileOutcome({required this.status, this.issue, this.evidence});

  /// Recorded status of the selected operation.
  final PruneFileStatus status;

  /// Verification, failure or recovery classification when available.
  final PruneIssue? issue;

  /// Latest observed evidence during preflight or recovery, when available.
  final PruneCheck? evidence;
}

/// Immutable journal revision for one explicitly confirmed pruning operation.
///
/// Revisions record authority, preflight, attempt admission and results.
/// [finished] means execution or reconciliation has stopped. Individual
/// outcomes can still be uncertain or unattempted.
///
/// Example:
/// ```dart
/// // execution is the durable result returned by PruneService.confirm.
/// final removed = execution.files.where((file) =>
///     file.status == PruneFileStatus.removed).length;
/// assert(removed <= execution.review.selection.files.length);
/// ```
final class PruneExecution {
  /// Binds an immutable review and ordered [files] at [revision].
  ///
  /// Throws [ArgumentError] for negative revisions or incomplete status sets.
  PruneExecution({
    required this.review,
    required this.revision,
    required this.finished,
    required Iterable<PruneFileOutcome> files,
  }) : files = List.unmodifiable(files) {
    if (revision < 0 || this.files.length != review.selection.files.length) {
      throw ArgumentError('Invalid pruning journal revision.');
    }
  }

  /// Authoritative review and confirmed evidence for every operation.
  final PruneReview review;

  /// Zero-based monotonically increasing journal revision.
  final int revision;

  /// Whether further attempts under this authorization are prohibited.
  final bool finished;

  /// Per-file outcomes in review order.
  final List<PruneFileOutcome> files;
}
