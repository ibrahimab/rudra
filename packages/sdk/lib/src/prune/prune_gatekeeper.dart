import 'package:rudra_events/rudra_events.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:uuid/uuid.dart';

import 'prune_models.dart';
import 'prune_ports.dart';

/// Authoritative execution gatekeeper for direct regular-file pruning.
///
/// Only the exact, currently retained review can be confirmed by its owner.
/// Each authorization is consumed before any asynchronous work. Global
/// preflight precedes mutation, and the adapter owns atomic enforcement.
/// Journal failures stop further work. Recovery observes uncertain files
/// without replaying destructive intents or inferring who removed a path.
///
/// Example:
/// ```dart
/// // gatekeeper belongs to the authoritative host. owner is the admitted
/// // session and selection contains individually marked filesystem entries.
/// final review = await gatekeeper.review(selection, owner);
/// if (!review.can_confirm) {
///   gatekeeper.cancel(review.id, owner);
/// }
/// ```
final class PruneGatekeeper {
  /// Borrows trusted path semantics, [mutation] and owner-scoped [journal].
  ///
  /// [events] receives reviews and successfully journaled revisions.
  /// [target_id] must match the configured target for every selection.
  PruneGatekeeper({
    required this.target_id,
    required this.path_semantics,
    required PruneMutation mutation,
    required PruneJournal journal,
    EventPublishers? events,
  }) : _reviewed = events?.publisher<PruneReview>(),
       _revisions = events?.publisher<PruneExecution>(),
       _mutation = mutation,
       _journal = journal;

  final EventPublisher<PruneReview>? _reviewed;
  final EventPublisher<PruneExecution>? _revisions;

  /// Single authoritative target binding.
  final String target_id;

  /// Native lexical path interpretation for submitted evidence.
  final TargetPathSemantics path_semantics;

  /// Separate native filesystem mutation and verification capability.
  final PruneMutation _mutation;

  /// Scope-bound journal providing durable execution evidence.
  final PruneJournal _journal;

  /// Pending reviews are weakly tied to their admitting session.
  final _reviews = Expando<PruneReview>('pending prune review');

  /// Whether review, execution or recovery currently owns the gate.
  bool _busy = false;

  /// Revalidates [selection] and issues a new review to authenticated [owner].
  ///
  /// Replaces any older review for that owner even if the request fails.
  /// Throws [PruneRequestException] for invalid paths, target or concurrent use.
  Future<PruneReview> review(PruneSelection selection, Object owner) =>
      _exclusive(() async {
        _reviews[owner] = null;
        _validate_selection(selection);
        final review = PruneReview(
          id: const Uuid().v4(),
          selection: selection,
          checks: [for (final file in selection.files) await _revalidate(file)],
        );
        _reviews[owner] = review;
        _reviewed?.publish(review);
        return review;
      });

  /// Revokes an unconfirmed matching review [id] belonging to [owner].
  ///
  /// Does not record an execution or invoke an adapter.
  void cancel(String id, Object owner) {
    if (_reviews[owner]?.id == id) _reviews[owner] = null;
  }

  /// Confirms exactly [id] for [owner] and executes under durable authorization.
  ///
  /// [is_connected] is the host's session liveness check. Throws a typed
  /// rejection for a stale or invalid review, or if execution is busy.
  /// Persistence failures propagate and no further work is admitted by
  /// this authorization. Call [read] to reconcile a lost or uncertain result.
  Future<PruneExecution> confirm(
    String id,
    Object owner, {
    required bool Function() is_connected,
  }) => _exclusive(() async {
    final review = _reviews[owner];
    if (review == null ||
        review.id != id ||
        !review.can_confirm ||
        !is_connected()) {
      throw const PruneRequestException(PruneRejection.invalid_review);
    }
    _reviews[owner] = null;
    await _reconcile_interrupted();

    final entries = review.selection.files;
    final outcomes = List.filled(
      entries.length,
      const PruneFileOutcome(status: PruneFileStatus.unattempted),
    );
    var revision = 0;

    // Authorization and the complete reviewed set share one durable revision.
    Future<PruneExecution> record({bool finished = false}) async {
      final result = PruneExecution(
        review: review,
        revision: revision++,
        finished: finished,
        files: outcomes,
      );
      await _journal.append(result);
      _revisions?.publish(result);
      return result;
    }

    await record();

    // Check the entire set before admitting the first removal. Unsupported
    // native guarantees are a preflight failure even if metadata still agrees.
    final preflight = [for (final entry in entries) await _revalidate(entry)];
    for (final (index, check) in preflight.indexed) {
      final issue =
          check.issue ??
          (_mutation.supports_identity_bound_removal
              ? null
              : PruneIssue.safeguard_unavailable);
      outcomes[index] = PruneFileOutcome(
        status: issue == null
            ? PruneFileStatus.unattempted
            : PruneFileStatus.blocked,
        issue: issue,
        evidence: check,
      );
    }
    if (outcomes.any((file) => file.status == PruneFileStatus.blocked)) {
      return record(finished: true);
    }
    await record();

    for (final (index, entry) in entries.indexed) {
      if (!is_connected()) break;
      final boundary = await _revalidate(entry);
      if (boundary.issue != null) {
        outcomes[index] = PruneFileOutcome(
          status: PruneFileStatus.blocked,
          issue: boundary.issue,
          evidence: boundary,
        );
        break;
      }
      if (!is_connected()) break;

      // Persist admission before entering the native call. A crash in this
      // window is deliberately indistinguishable from a lost native result.
      outcomes[index] = PruneFileOutcome(
        status: PruneFileStatus.attempting,
        evidence: boundary,
      );
      await record();
      if (!is_connected()) {
        outcomes[index] = PruneFileOutcome(
          status: PruneFileStatus.unattempted,
          evidence: boundary,
        );
        break;
      }

      final result = outcomes[index] = await _remove(
        boundary.current!,
        boundary,
      );
      await record();
      // A failure or uncertainty terminates this authorization. Remaining
      // entries stay available for a fresh selection and explicit review.
      if (result.status != PruneFileStatus.removed) break;
    }
    return record(finished: true);
  });

  /// Reads this trusted owner's recorded execution [id], reconciling if needed.
  ///
  /// An absent record returns null. A recovered operation is never retried.
  Future<PruneExecution?> read(String id) => _exclusive(() async {
    final execution = await _journal.read(id);
    return execution == null ? null : _reconcile(execution);
  });

  /// Reconciles unfinished durable executions before admitting new mutations.
  ///
  /// Intended for host startup after exclusive ownership has been acquired.
  Future<void> reconcile_interrupted() => _exclusive(_reconcile_interrupted);

  /// Resolves prior uncertainty by observation, never by invoking removal.
  Future<void> _reconcile_interrupted() async {
    for (final execution in await _journal.unfinished()) {
      await _reconcile(execution);
    }
  }

  /// Observes an interrupted attempt and commits a terminal recovery revision.
  Future<PruneExecution> _reconcile(PruneExecution execution) async {
    if (execution.finished) return execution;
    final outcomes = execution.files.toList();
    for (final (index, outcome) in execution.files.indexed) {
      if (outcome.status != PruneFileStatus.attempting &&
          outcome.status != PruneFileStatus.uncertain)
        continue;
      outcomes[index] = PruneFileOutcome(
        status: PruneFileStatus.uncertain,
        issue: PruneIssue.interrupted,
        evidence: await _revalidate(execution.review.selection.files[index]),
      );
    }
    final reconciled = PruneExecution(
      review: execution.review,
      revision: execution.revision + 1,
      finished: true,
      files: outcomes,
    );
    await _journal.append(reconciled);
    _revisions?.publish(reconciled);
    return reconciled;
  }

  /// Rejects selections that fail target binding or lexical path admission.
  void _validate_selection(PruneSelection selection) {
    if (selection.target_id != target_id) {
      throw const PruneRequestException(PruneRejection.invalid_selection);
    }
    try {
      for (final entry in selection.files) {
        if (entry.path.value.length > 4096 ||
            path_semantics.components(entry.path).isEmpty) {
          throw ArgumentError('Invalid file path.');
        }
      }
    } on ArgumentError {
      throw const PruneRequestException(PruneRejection.invalid_selection);
    }
  }

  /// Compares the exact selected path, type, identity and material metadata.
  ///
  /// Access time can change as a consequence of inspection or reading.
  Future<PruneCheck> _revalidate(FilesystemEntry expected) async {
    final PruneCheck observed;
    try {
      observed = await _mutation.inspect(expected.path);
    } catch (_) {
      // An unavailable inspection does not establish that the object matches.
      return const PruneCheck(issue: PruneIssue.unverifiable);
    }
    if (observed.issue != null) return observed;
    final current = observed.current;
    if (current?.kind == FilesystemEntryKind.symbolicLink) {
      return PruneCheck(current: current, issue: PruneIssue.symbolic_link);
    }
    final before = expected.metadata;
    final after = current?.metadata;
    if (current == null ||
        after == null ||
        before.identity == null ||
        after.identity == null ||
        before.logical_size_bytes == null ||
        after.logical_size_bytes == null ||
        before.modified_at == null ||
        after.modified_at == null) {
      return PruneCheck(current: current, issue: PruneIssue.unverifiable);
    }
    final matches =
        current.path.value == expected.path.value &&
        current.kind == FilesystemEntryKind.regularFile &&
        before.identity!.filesystem_id == after.identity!.filesystem_id &&
        before.identity!.entry_id == after.identity!.entry_id &&
        before.logical_size_bytes == after.logical_size_bytes &&
        before.allocated_size_bytes == after.allocated_size_bytes &&
        before.modified_at == after.modified_at &&
        before.created_at == after.created_at &&
        before.permissions?.posix_mode == after.permissions?.posix_mode;
    return PruneCheck(
      current: current,
      issue: matches ? null : PruneIssue.changed,
    );
  }

  /// Treats unexpected adapter returns or exceptions as indeterminate effects.
  Future<PruneFileOutcome> _remove(
    FilesystemEntry entry,
    PruneCheck boundary,
  ) async {
    PruneFileOutcome? result;
    try {
      result = await _mutation.remove(entry);
    } catch (_) {
      // An exception cannot establish whether the adapter reached removal.
    }
    if (result != null &&
        (result.status == PruneFileStatus.removed ||
            result.status == PruneFileStatus.failed ||
            result.status == PruneFileStatus.blocked)) {
      return PruneFileOutcome(
        status: result.status,
        issue: result.issue,
        evidence: boundary,
      );
    }
    return PruneFileOutcome(
      status: PruneFileStatus.uncertain,
      issue: PruneIssue.interrupted,
      evidence: await _revalidate(entry),
    );
  }

  /// Serializes reviews, reconciliation and execution for this target owner.
  Future<T> _exclusive<T>(Future<T> Function() operation) async {
    if (_busy) throw const PruneRequestException(PruneRejection.busy);
    _busy = true;
    try {
      return await operation();
    } finally {
      _busy = false;
    }
  }
}
