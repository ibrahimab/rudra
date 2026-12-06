import 'package:rudra_target_contracts/rudra_target_contracts.dart';

import 'prune_models.dart';

/// Target-specific verification and narrowly scoped permanent removal.
///
/// Adapters must reject an entry whose identity, kind or required metadata
/// cannot be enforced at the native operation boundary. No operation may
/// follow symbolic links, move a file or expand to other paths.
///
/// Example:
/// ```dart
/// // adapter is the configured PruneMutation of the authoritative host.
/// final check = await adapter.inspect(TargetPath('/workspace/example'));
/// assert(check.current != null || check.issue != null);
/// ```
abstract interface class PruneMutation {
  /// Whether this adapter can enforce identity-bound regular-file removal.
  bool get supports_identity_bound_removal;

  /// Observes exactly [path] without following any symbolic link.
  ///
  /// Returns current metadata or a typed issue. This performs no mutation.
  Future<PruneCheck> inspect(TargetPath path);

  /// Attempts permanent removal of exactly the [reviewed] regular-file entry.
  ///
  /// The adapter must bind the native operation to this evidence. Returns
  /// removed, failed, blocked or uncertain. A failure whose effect is unknown
  /// must produce uncertainty or throw. The gatekeeper never retries it.
  Future<PruneFileOutcome> remove(FilesystemEntry reviewed);
}

/// Owner-scoped append-only storage for confirmed pruning and its outcomes.
///
/// Persistence must commit each revision durably before returning. Revision
/// zero is a unique admission. Later revisions append in consecutive order.
///
/// Example:
/// ```dart
/// // journal is the configured PruneJournal for a trusted host owner.
/// // admission is the gatekeeper's immutable revision zero.
/// await journal.append(admission);
/// final restored = await journal.read(admission.review.id);
/// assert(restored?.revision == 0);
/// ```
abstract interface class PruneJournal {
  /// Commits [execution] or throws without authorizing another attempt.
  Future<void> append(PruneExecution execution);

  /// Reads the latest committed revision for [id] in the trusted owner scope.
  Future<PruneExecution?> read(String id);

  /// Reads the latest revision of each unfinished execution for this owner.
  Future<List<PruneExecution>> unfinished();
}
