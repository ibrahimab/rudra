import 'dart:io';

import 'package:rudra_persistence_sqlite/rudra_persistence_sqlite.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

/// Verifies pruning revisions through actual independent SQLite connections.
void main() {
  test(
    'preserves interrupted authorization across restart and scopes owner reads',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'rudra-prune-db-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final database = File('${directory.path}/prune.sqlite');
      final file = FilesystemEntry(
        path: TargetPath('/selected/file'),
        kind: FilesystemEntryKind.regularFile,
        metadata: FilesystemMetadata(
          identity: FilesystemIdentity(
            filesystem_id: 'fixture',
            entry_id: 'file',
          ),
          logical_size_bytes: 4096,
          modified_at: DateTime.utc(2025),
        ),
      );
      final review = PruneReview(
        id: 'durable-pruning-review',
        selection: PruneSelection(target_id: 'fixture', files: [file]),
        checks: [PruneCheck(current: file)],
      );

      final initial = _open(database, 'owner');
      try {
        expect(await initial.prune_journal.unfinished(), isEmpty);
        expect(await database.exists(), isFalse);
        final authorization = PruneExecution(
          review: review,
          revision: 0,
          finished: false,
          files: const [PruneFileOutcome(status: PruneFileStatus.unattempted)],
        );
        await initial.prune_journal.append(authorization);
        await expectLater(
          initial.prune_journal.append(authorization),
          throwsStateError,
        );
        await initial.prune_journal.append(
          PruneExecution(
            review: review,
            revision: 1,
            finished: false,
            files: const [PruneFileOutcome(status: PruneFileStatus.attempting)],
          ),
        );
      } finally {
        await initial.close();
      }

      final restored = _open(database, 'owner');
      final other = _open(database, 'other');
      try {
        expect(await other.prune_journal.read(review.id), isNull);
        expect(await other.prune_journal.unfinished(), isEmpty);
        final pending = (await restored.prune_journal.unfinished()).single;
        expect(
          pending.review.selection.files.single.path.value,
          file.path.value,
        );
        expect(pending.files.single.status, PruneFileStatus.attempting);

        final gatekeeper = PruneGatekeeper(
          target_id: 'fixture',
          path_semantics: const PosixTargetPathSemantics(),
          mutation: const _MissingFileProbe(),
          journal: restored.prune_journal,
        );
        await gatekeeper.reconcile_interrupted();
        final result = (await restored.prune_journal.read(review.id))!;
        expect(result.finished, isTrue);
        expect(result.revision, 2);
        expect(result.files.single.status, PruneFileStatus.uncertain);
        expect(result.files.single.evidence!.issue, PruneIssue.missing);
        expect(await restored.prune_journal.unfinished(), isEmpty);
        await expectLater(
          restored.prune_journal.append(
            PruneExecution(
              review: review,
              revision: 3,
              finished: true,
              files: result.files,
            ),
          ),
          throwsStateError,
        );
      } finally {
        await other.close();
        await restored.close();
      }
    },
  );
}

/// Opens the existing persistence implementation using a trusted fixture owner.
RudraSqlitePersistence _open(File file, String scope) => RudraSqlitePersistence(
  database_file: file,
  scope_id: scope,
  runtime: WorkflowRuntime.standard(),
);

/// Recovery fixture that can only observe and must never be asked to remove.
final class _MissingFileProbe implements PruneMutation {
  /// Creates a stateless observation substitute.
  const _MissingFileProbe();

  @override
  bool get supports_identity_bound_removal => false;

  @override
  Future<PruneCheck> inspect(TargetPath path) async =>
      const PruneCheck(issue: PruneIssue.missing);

  @override
  Future<PruneFileOutcome> remove(FilesystemEntry reviewed) async =>
      throw StateError('Recovery must not invoke mutation.');
}
