import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

/// Exercises reusable pruning policy without performing filesystem mutation.
void main() {
  test('prune observers see only journaled revisions and cannot authorize mutation', () async {
    final fixture = _Fixture();
    final events = EventRegistry();
    addTearDown(events.dispose);
    final revisions = <PruneExecution>[];
    final reviews = <PruneReview>[];
    events.subscribe<PruneReview>(reviews.add);
    events.subscribe<PruneExecution>(revisions.add);
    final gate = fixture.new_gatekeeper(events: events);
    final review = await gate.review(fixture.selection, fixture.owner);
    await events.drain();
    expect(reviews.single, same(review));
    fixture.journal.fail_on_revision = 1;
    await expectLater(
      gate.confirm(review.id, fixture.owner, is_connected: () => true),
      throwsStateError,
    );
    await events.drain();
    expect(revisions.single, same(fixture.journal.records[review.id]!.single));
    expect(fixture.adapter.attempts, isEmpty);
  });

  test('review is session-bound, revocable and single-use', () async {
    final fixture = _Fixture();
    final review = await fixture.review();
    expect(review.can_confirm, isTrue);
    await expectLater(
      fixture.gate.confirm(review.id, Object(), is_connected: () => true),
      throwsA(isA<PruneRequestException>()),
    );
    fixture.gate.cancel(review.id, fixture.owner);
    await expectLater(
      fixture.confirm(review),
      throwsA(isA<PruneRequestException>()),
    );
    expect(fixture.journal.records, isEmpty);
    expect(fixture.adapter.attempts, isEmpty);

    final approved = await fixture.review();
    final execution = await fixture.confirm(approved);
    expect(execution.files.map((file) => file.status), [
      PruneFileStatus.removed,
      PruneFileStatus.removed,
    ]);
    await expectLater(
      fixture.confirm(approved),
      throwsA(isA<PruneRequestException>()),
    );
    expect(fixture.adapter.attempts, ['/owned/first', '/owned/second']);
  });

  test('review rejects changed metadata and another target', () async {
    final fixture = _Fixture();
    fixture.adapter.entries['/owned/first'] = _entry('/owned/first', '1', 17);
    final review = await fixture.review();
    expect(review.can_confirm, isFalse);
    expect(review.checks.first.issue, PruneIssue.changed);
    expect(review.checks.first.current!.metadata.logical_size_bytes, 17);
    expect(fixture.adapter.attempts, isEmpty);
    await expectLater(
      fixture.gate.review(
        PruneSelection(target_id: 'other', files: fixture.selection.files),
        fixture.owner,
      ),
      throwsA(
        isA<PruneRequestException>().having(
          (error) => error.reason,
          'reason',
          PruneRejection.invalid_selection,
        ),
      ),
    );
  });

  test(
    'replacement after review stops all mutations at global preflight',
    () async {
      final fixture = _Fixture();
      final review = await fixture.review();
      fixture.adapter.entries['/owned/second'] = _entry(
        '/owned/second',
        'replacement',
      );
      final result = await fixture.confirm(review);
      expect(fixture.adapter.attempts, isEmpty);
      expect(result.files.map((file) => file.status), [
        PruneFileStatus.unattempted,
        PruneFileStatus.blocked,
      ]);
      expect(result.files.last.issue, PruneIssue.changed);
      expect(
        result.files.last.evidence!.current!.metadata.identity!.entry_id,
        'replacement',
      );
    },
  );

  test('symbolic link substituted between global and per-file validation blocks remaining work', () async {
    final fixture = _Fixture();
    final review = await fixture.review();
    fixture.adapter.on_remove = (entry) {
      fixture.adapter.entries['/owned/second'] = FilesystemEntry(
        path: TargetPath('/owned/second'),
        kind: FilesystemEntryKind.symbolicLink,
        metadata: _entry('/owned/second', 'link').metadata,
      );
      return const PruneFileOutcome(status: PruneFileStatus.removed);
    };
    final result = await fixture.confirm(review);
    expect(fixture.adapter.attempts, ['/owned/first']);
    expect(result.files.first.status, PruneFileStatus.removed);
    expect(result.files.last.status, PruneFileStatus.blocked);
    expect(result.files.last.issue, PruneIssue.symbolic_link);
  });

  test('per-file permission denial retains successful, failed and unattempted outcomes', () async {
    final fixture = _Fixture(three: true);
    final review = await fixture.review();
    fixture.adapter.on_remove = (entry) => entry.path.value.endsWith('/second')
        ? const PruneFileOutcome(
            status: PruneFileStatus.failed,
            issue: PruneIssue.permission_denied,
          )
        : const PruneFileOutcome(status: PruneFileStatus.removed);
    final result = await fixture.confirm(review);
    expect(fixture.adapter.attempts, ['/owned/first', '/owned/second']);
    expect(result.files.map((file) => file.status), [
      PruneFileStatus.removed,
      PruneFileStatus.failed,
      PruneFileStatus.unattempted,
    ]);
    expect(result.files[1].issue, PruneIssue.permission_denied);
    expect(result.finished, isTrue);
    final revisions = fixture.journal.records[review.id]!;
    expect(
      revisions.first.files.every(
        (file) => file.status == PruneFileStatus.unattempted,
      ),
      isTrue,
    );
    expect(
      revisions.any(
        (revision) => revision.files[1].status == PruneFileStatus.attempting,
      ),
      isTrue,
    );
    expect(revisions.last, same(result));
  });

  test('reported uncertainty stops execution without inferring success from absence', () async {
    final fixture = _Fixture();
    final review = await fixture.review();
    fixture.adapter.on_remove = (entry) {
      fixture.adapter.entries.remove(entry.path.value);
      throw StateError('lost native reply');
    };
    final result = await fixture.confirm(review);
    expect(result.files.first.status, PruneFileStatus.uncertain);
    expect(result.files.first.evidence!.issue, PruneIssue.missing);
    expect(result.files.last.status, PruneFileStatus.unattempted);
    expect(fixture.adapter.attempts, ['/owned/first']);
  });

  test('interrupted durable admission is reconciled without repeating native removal', () async {
    final fixture = _Fixture();
    final review = await fixture.review();
    fixture.journal.fail_on_revision = 3;
    fixture.adapter.on_remove = (entry) {
      fixture.adapter.entries.remove(entry.path.value);
      return const PruneFileOutcome(status: PruneFileStatus.removed);
    };
    await expectLater(fixture.confirm(review), throwsStateError);
    expect(
      (await fixture.journal.read(review.id))!.files.first.status,
      PruneFileStatus.attempting,
    );

    fixture.journal.fail_on_revision = null;
    final restored = fixture.new_gatekeeper();
    await restored.reconcile_interrupted();
    final result = (await restored.read(review.id))!;
    expect(result.finished, isTrue);
    expect(result.files.first.status, PruneFileStatus.uncertain);
    expect(result.files.first.evidence!.issue, PruneIssue.missing);
    expect(result.files.last.status, PruneFileStatus.unattempted);
    expect(fixture.adapter.attempts, ['/owned/first']);
  });

  test(
    'disconnect during durable admission leaves the candidate unattempted',
    () async {
      final fixture = _Fixture();
      final review = await fixture.review();
      var connected = true;
      fixture.journal.on_append = (result) {
        if (result.revision == 2) connected = false;
      };
      final result = await fixture.gate.confirm(
        review.id,
        fixture.owner,
        is_connected: () => connected,
      );
      expect(
        result.files.every(
          (file) => file.status == PruneFileStatus.unattempted,
        ),
        isTrue,
      );
      expect(fixture.adapter.attempts, isEmpty);
    },
  );
}

/// Composes an independent reusable gatekeeper with synthetic evidence.
final class _Fixture {
  /// Creates two or three explicitly selected regular files.
  _Fixture({bool three = false}) {
    final entries = [
      _entry('/owned/first', '1'),
      _entry('/owned/second', '2'),
      if (three) _entry('/owned/third', '3'),
    ];
    adapter.entries.addEntries(
      entries.map((entry) => MapEntry(entry.path.value, entry)),
    );
    selection = PruneSelection(target_id: 'fixture', files: entries);
    gate = new_gatekeeper();
  }

  /// Trusted in-process test session.
  final owner = Object();

  /// Synthetic metadata and mutation outcomes.
  final adapter = _Mutation();

  /// Append-only recording substitute.
  final journal = _Journal();

  /// Explicitly marked files.
  late final PruneSelection selection;

  /// Authority under test.
  late final PruneGatekeeper gate;

  /// Creates a new authority reading the same durable journal substitute.
  PruneGatekeeper new_gatekeeper({EventPublishers? events}) => PruneGatekeeper(
    events: events,
    target_id: 'fixture',
    path_semantics: const PosixTargetPathSemantics(),
    mutation: adapter,
    journal: journal,
  );

  /// Prepares a fresh review under this owner.
  Future<PruneReview> review() => gate.review(selection, owner);

  /// Explicitly confirms this fixture's complete review.
  Future<PruneExecution> confirm(PruneReview review) =>
      gate.confirm(review.id, owner, is_connected: () => true);
}

/// Creates a complete synthetic file observation.
FilesystemEntry _entry(String path, String id, [int size = 10]) =>
    FilesystemEntry(
      path: TargetPath(path),
      kind: FilesystemEntryKind.regularFile,
      metadata: FilesystemMetadata(
        identity: FilesystemIdentity(filesystem_id: 'fixture', entry_id: id),
        logical_size_bytes: size,
        modified_at: DateTime.utc(2025),
      ),
    );

/// Synthetic adapter exercised only against in-memory observations.
final class _Mutation implements PruneMutation {
  /// Current entries indexed by path.
  final entries = <String, FilesystemEntry>{};

  /// Exact sequence of admitted remove calls.
  final attempts = <String>[];

  /// Optional per-call behavior.
  PruneFileOutcome Function(FilesystemEntry)? on_remove;

  @override
  bool get supports_identity_bound_removal => true;

  @override
  Future<PruneCheck> inspect(TargetPath path) async {
    final entry = entries[path.value];
    return PruneCheck(
      current: entry,
      issue: entry == null ? PruneIssue.missing : null,
    );
  }

  @override
  Future<PruneFileOutcome> remove(FilesystemEntry reviewed) async {
    attempts.add(reviewed.path.value);
    return on_remove?.call(reviewed) ??
        const PruneFileOutcome(status: PruneFileStatus.removed);
  }
}

/// Test-owned journal with a seam for an interrupted durable write.
final class _Journal implements PruneJournal {
  /// Recorded immutable revisions per identity.
  final records = <String, List<PruneExecution>>{};

  /// Revision where the simulated writer will fail.
  int? fail_on_revision;

  /// Optional observation after a revision commits.
  void Function(PruneExecution)? on_append;

  @override
  Future<void> append(PruneExecution execution) async {
    if (execution.revision == fail_on_revision)
      throw StateError('writer interrupted');
    (records[execution.review.id] ??= []).add(execution);
    on_append?.call(execution);
  }

  @override
  Future<PruneExecution?> read(String id) async => records[id]?.last;

  @override
  Future<List<PruneExecution>> unfinished() async => [
    for (final history in records.values)
      if (!history.last.finished) history.last,
  ];
}
