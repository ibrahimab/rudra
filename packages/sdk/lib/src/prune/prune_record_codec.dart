import '../filesystem/messaging/serialization/filesystem_entry_codec.dart';

import 'prune_models.dart';

/// Encodes version-one pruning records for persistence and connected results.
///
/// The representation preserves complete review evidence and outcomes.
/// A schema or wire envelope specifies the version independently.
///
/// Example:
/// ```dart
/// // execution is a PruneExecution returned by the pruning gatekeeper.
/// const codec = PruneRecordCodec();
/// final restored = codec.decode(codec.encode(execution));
/// assert(restored.review.id == execution.review.id);
/// ```
final class PruneRecordCodec {
  /// Creates a stateless pruning record codec.
  const PruneRecordCodec();

  /// Entry encoding shared with other filesystem capabilities.
  static const _entries = FilesystemEntryCodec();

  /// Encodes the confirmed review and each file's immutable outcome.
  Object encode(PruneExecution execution) => [
    encode_review(execution.review),
    execution.revision,
    execution.finished,
    [
      for (final outcome in execution.files)
        [
          outcome.status.name,
          outcome.issue?.name,
          _encode_check(outcome.evidence),
        ],
    ],
  ];

  /// Decodes an execution or throws [FormatException] for malformed records.
  PruneExecution decode(Object? payload) {
    if (payload case [
      final review,
      int revision,
      bool finished,
      List<Object?> items,
    ]) {
      try {
        return PruneExecution(
          review: decode_review(review),
          revision: revision,
          finished: finished,
          files: items.map(_decode_outcome),
        );
      } on ArgumentError {
        throw const FormatException('Invalid pruning execution values.');
      }
    }
    throw const FormatException('Invalid pruning execution.');
  }

  /// Encodes a review with exactly one check for each candidate.
  Object encode_review(PruneReview review) => [
    review.id,
    encode_selection(review.selection),
    review.checks.map(_encode_check).toList(),
  ];

  /// Decodes a review or throws [FormatException].
  PruneReview decode_review(Object? payload) {
    if (payload case [String id, final selection, List<Object?> items]
        when id.isNotEmpty && items.length <= PruneSelection.maximum_files) {
      try {
        return PruneReview(
          id: id,
          selection: decode_selection(selection),
          checks: items.map(_decode_check),
        );
      } on ArgumentError {
        throw const FormatException('Invalid pruning review values.');
      }
    }
    throw const FormatException('Invalid pruning review.');
  }

  /// Encodes the immutable target and ordered paths with baseline observations.
  Object encode_selection(PruneSelection selection) => [
    selection.target_id,
    selection.files.map(_entries.encode).toList(),
  ];

  /// Decodes a selection or throws [FormatException].
  PruneSelection decode_selection(Object? payload) {
    if (payload case [String target, List<Object?> files]
        when files.length <= PruneSelection.maximum_files) {
      try {
        return PruneSelection(
          target_id: target,
          files: files.map(_entries.decode),
        );
      } on ArgumentError {
        throw const FormatException('Invalid pruning selection values.');
      }
    }
    throw const FormatException('Invalid pruning selection.');
  }

  /// Encodes observation evidence independently of its classification.
  Object? _encode_check(PruneCheck? check) => check == null
      ? null
      : [
          if (check.current case final entry?) _entries.encode(entry) else null,
          check.issue?.name,
        ];

  /// Decodes one non-null check or throws [FormatException].
  PruneCheck _decode_check(Object? payload) {
    if (payload case [final entry, final String? issue]) {
      return PruneCheck(
        current: entry == null ? null : _entries.decode(entry),
        issue: issue == null ? null : PruneIssue.values.byName(issue),
      );
    }
    throw const FormatException('Invalid pruning check.');
  }

  /// Decodes a file outcome preserving uncertain and unattempted states.
  PruneFileOutcome _decode_outcome(Object? payload) {
    if (payload case [String status, final String? issue, final evidence]) {
      return PruneFileOutcome(
        status: PruneFileStatus.values.byName(status),
        issue: issue == null ? null : PruneIssue.values.byName(issue),
        evidence: evidence == null ? null : _decode_check(evidence),
      );
    }
    throw const FormatException('Invalid pruning outcome.');
  }
}
