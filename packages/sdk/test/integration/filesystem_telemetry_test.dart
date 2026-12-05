import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

import '../telemetry/support/telemetry_fixture.dart';

/// Exercises the observation-to-telemetry path independently of persistent
/// workflow state.
void main() {
  group('Filesystem telemetry integration', () {
    test('measures traversal without changing analytical results', () async {
      final fixture = TelemetryFixture();

      addTearDown(fixture.close);

      final target = _FileTarget();

      final filesystem = FilesystemCapabilities(target: target);

      final execution = fixture.source.begin();

      final orchestrator = AnalyzerOrchestrator([LargestFilesAnalyzer()]);

      final traversal = await filesystem.traversal.traverse(
        scope: _scope(filesystem),
        on_observation: compose_observation_consumers([
          execution.consume,
          orchestrator.analyze,
        ]),
      );

      expect(traversal.status, TraversalStatus.completed);
      expect(traversal.coverage.is_complete, isTrue);
      expect(target.root.disposed, isTrue);

      // Traversal completion alone does not establish examination completion.
      expect(execution.is_active, isTrue);

      final report = orchestrator.finalize();

      execution.finish(ExecutionTelemetryStatus.completed);

      final artifact = report.artifacts_of<LargestFilesArtifact>().single;

      expect(artifact.files.single.path.value, '/workspace/file');
      expect(artifact.files.single.logical_size_bytes, 4096);

      final snapshot = fixture.source.current.execution!;

      expect(snapshot.regular_files, 1);
      expect(snapshot.logical_bytes, 4096);
      expect(snapshot.status, ExecutionTelemetryStatus.completed);
    });

    test('cancellation becomes terminal only after resource release', () async {
      final fixture = TelemetryFixture();

      addTearDown(fixture.close);

      final target = _FileTarget();

      final filesystem = FilesystemCapabilities(target: target);

      final cancellation = TraversalCancellation();

      final execution = fixture.source.begin();

      final traversal = await filesystem.traversal.traverse(
        scope: _scope(filesystem),
        cancellation: cancellation,
        on_observation: compose_observation_consumers([
          execution.consume,
          (_) {
            cancellation.request();
          },
        ]),
      );

      expect(traversal.status, TraversalStatus.cancelled);
      expect(target.root.disposed, isTrue);
      expect(execution.is_active, isTrue);

      execution.finish(ExecutionTelemetryStatus.cancelled);

      expect(
        fixture.source.current.execution!.status,
        ExecutionTelemetryStatus.cancelled,
      );
    });

    test('retains measurements when a subsequent consumer fails', () async {
      final fixture = TelemetryFixture();

      addTearDown(fixture.close);

      final target = _FileTarget();

      final filesystem = FilesystemCapabilities(target: target);

      final failure = StateError('Injected consumer failure.');

      final execution = fixture.source.begin();

      await expectLater(
        filesystem.traversal.traverse(
          scope: _scope(filesystem),
          on_observation: compose_observation_consumers([
            execution.consume,
            (_) => throw failure,
          ]),
        ),
        throwsA(same(failure)),
      );

      expect(target.root.disposed, isTrue);

      execution.finish(ExecutionTelemetryStatus.failed);

      final snapshot = fixture.source.current.execution!;

      expect(snapshot.status, ExecutionTelemetryStatus.failed);
      expect(snapshot.observed_entries, 1);
      expect(snapshot.logical_bytes, 4096);
    });

    test('disposal failure prevents successful execution outcome', () async {
      final fixture = TelemetryFixture();

      addTearDown(fixture.close);

      final target = _FileTarget(
        disposal_failure: StateError('Injected disposal failure.'),
      );

      final filesystem = FilesystemCapabilities(target: target);

      final execution = fixture.source.begin();

      await expectLater(
        filesystem.traversal.traverse(
          scope: _scope(filesystem),
          on_observation: execution.consume,
        ),
        throwsA(isA<TraversalDisposalException>()),
      );

      expect(target.root.disposal_attempted, isTrue);
      expect(target.root.disposed, isFalse);

      execution.finish(ExecutionTelemetryStatus.failed);

      expect(
        fixture.source.current.execution!.status,
        ExecutionTelemetryStatus.failed,
      );
    });

    test(
      'analytical finalization failure prevents successful outcome',
      () async {
        final fixture = TelemetryFixture();

        addTearDown(fixture.close);

        final target = _FileTarget();

        final filesystem = FilesystemCapabilities(target: target);

        final failure = StateError('Injected finalization failure.');

        final orchestrator = AnalyzerOrchestrator([_FailingAnalyzer(failure)]);

        final execution = fixture.source.begin();

        await filesystem.traversal.traverse(
          scope: _scope(filesystem),
          on_observation: compose_observation_consumers([
            execution.consume,
            orchestrator.analyze,
          ]),
        );

        expect(target.root.disposed, isTrue);

        expect(orchestrator.finalize, throwsA(same(failure)));

        execution.finish(ExecutionTelemetryStatus.failed);

        expect(
          fixture.source.current.execution!.status,
          ExecutionTelemetryStatus.failed,
        );
      },
    );
  });
}

/// Resolves an entire-base scope using the existing [filesystem] capabilities.
///
/// Returns an immutable effective scope without filesystem operations.
EffectiveScope _scope(FilesystemCapabilities filesystem) {
  return filesystem.tree_shaking.shake(
    filesystem.scope.entire(base: TargetPath('/workspace/file')),
  );
}

/// Supplies a deterministic regular-file traversal target.
final class _FileTarget implements TargetTraversal {
  /// Creates a target with an optional [disposal_failure].
  _FileTarget({Object? disposal_failure})
    : root = _FileRoot(disposal_failure: disposal_failure);

  /// Owned synthetic traversal root.
  final _FileRoot root;

  @override
  final TargetPathSemantics path_semantics = const PosixTargetPathSemantics();

  /// Establishes the synthetic root at [path].
  ///
  /// Acquires no native resources.
  @override
  Future<TraversalRoot> establish_root(
    TargetPath path, {
    required int directory_budget,
  }) async {
    return root;
  }
}

/// Represents an instrumented regular-file traversal root.
final class _FileRoot implements TraversalRoot {
  /// Creates a root with an optional injected [disposal_failure].
  _FileRoot({this.disposal_failure});

  /// Optional failure preventing confirmed resource disposal.
  final Object? disposal_failure;

  /// Whether resource disposal was attempted.
  bool disposal_attempted = false;

  /// Whether resource disposal was confirmed.
  bool disposed = false;

  @override
  final FilesystemEntry entry = FilesystemEntry(
    path: TargetPath('/workspace/file'),
    kind: FilesystemEntryKind.regularFile,
    metadata: FilesystemMetadata(
      logical_size_bytes: 4096,
      identity: FilesystemIdentity(
        filesystem_id: 'fixture-volume',
        entry_id: 'fixture-file',
      ),
    ),
  );

  @override
  TargetPath get requested_path => entry.path;

  @override
  TargetPath get established_path => entry.path;

  @override
  int get directory_resources => 0;

  @override
  TraversalDirectory? get directory => null;

  /// Verifies that the synthetic resource remains available.
  @override
  Future<void> verify() async {
    if (disposed) {
      throw StateError('Synthetic root has been disposed.');
    }
  }

  /// Attempts resource disposal and records its outcome.
  @override
  Future<void> dispose() async {
    disposal_attempted = true;

    final failure = disposal_failure;

    if (failure != null) {
      throw failure;
    }

    disposed = true;
  }
}

/// Analytical consumer that fails during finalization.
final class _FailingAnalyzer implements Analyzer<LargestFilesArtifact> {
  /// Creates an analyzer propagating [failure] during finalization.
  _FailingAnalyzer(this.failure);

  /// Injected analytical finalization failure.
  final Object failure;

  /// Successfully consumes the supplied [observation].
  @override
  void analyze(FilesystemObservation observation) {}

  /// Propagates the injected analytical failure.
  @override
  LargestFilesArtifact finalize() => throw failure;
}
