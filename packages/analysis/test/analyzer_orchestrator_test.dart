import 'dart:async';

import 'package:rudra_analysis/rudra_analysis.dart';
import 'package:rudra_target_contracts/rudra_target_observation.dart';
import 'package:test/test.dart';

import 'support/observations.dart';

/// Verifies ordered consumption, finalization and propagation of analyzer
/// failures.
void main() {
  group('AnalyzerOrchestrator', () {
    test('delivers synchronous observations in composition order', () {
      final calls = <String>[];

      final orchestrator = AnalyzerOrchestrator([
        _Analyzer('a', calls),
        _Analyzer('b', calls),
      ]);

      orchestrator.analyze(observed('/one', 1));
      orchestrator.analyze(observed('/two', 2));

      expect(calls, ['a:/one', 'b:/one', 'a:/two', 'b:/two']);

      final report = orchestrator.finalize();

      expect(calls, [
        'a:/one',
        'b:/one',
        'a:/two',
        'b:/two',
        'a:finalize',
        'b:finalize',
      ]);

      expect(
        report.artifacts_of<_Artifact>().map((artifact) => artifact.count),
        [2, 2],
      );

      expect(
        () => orchestrator.analyze(observed('/late', 1)),
        throwsStateError,
      );

      expect(orchestrator.finalize, throwsStateError);
    });

    test('awaits asynchronous analyzers sequentially', () async {
      final calls = <String>[];

      final first = Completer<void>();
      final second = Completer<void>();
      final second_started = Completer<void>();

      final orchestrator = AnalyzerOrchestrator([
        _Analyzer('a', calls, consume: () => first.future),
        _Analyzer(
          'b',
          calls,
          consume: () {
            second_started.complete();
            return second.future;
          },
        ),
        _Analyzer('c', calls),
      ]);

      final pending = orchestrator.analyze(observed('/file', 1));

      expect(calls, ['a:/file']);

      expect(
        () => orchestrator.analyze(observed('/other', 2)),
        throwsStateError,
      );

      expect(orchestrator.finalize, throwsStateError);

      first.complete();

      await second_started.future;

      expect(calls, ['a:/file', 'b:/file']);

      second.complete();

      await pending;

      expect(calls, ['a:/file', 'b:/file', 'c:/file']);

      expect(orchestrator.finalize().artifacts.length, 3);
    });

    test('copies the explicitly composed analyzer collection', () {
      final source = <Analyzer<AnalyticalArtifact>>[_Analyzer('a', [])];

      final orchestrator = AnalyzerOrchestrator(source);

      source.clear();

      orchestrator.analyze(observed('/file', 1));

      expect(orchestrator.finalize().artifacts_of<_Artifact>().single.count, 1);
    });

    test('rejects duplicate analyzer instances', () {
      final analyzer = _Analyzer('a', []);

      expect(
        () => AnalyzerOrchestrator([analyzer, analyzer]),
        throwsArgumentError,
      );

      // Rejected composition must not claim any supplied analyzer.
      final orchestrator = AnalyzerOrchestrator([analyzer]);

      expect(orchestrator.finalize().artifacts.length, 1);
    });

    test('rejects analyzer ownership reuse', () {
      final analyzer = _Analyzer('a', []);

      final first = AnalyzerOrchestrator([analyzer]);

      expect(() => AnalyzerOrchestrator([analyzer]), throwsStateError);

      first.finalize();

      expect(() => AnalyzerOrchestrator([analyzer]), throwsStateError);
    });

    test('rejects reentrant analytical consumption', () {
      late final AnalyzerOrchestrator orchestrator;

      orchestrator = AnalyzerOrchestrator([
        _Analyzer(
          'a',
          [],
          consume: () {
            orchestrator.analyze(observed('/nested', 1));
          },
        ),
      ]);

      expect(
        () => orchestrator.analyze(observed('/outer', 1)),
        throwsStateError,
      );

      expect(orchestrator.finalize, throwsStateError);
    });

    test('propagates synchronous consumption failures', () {
      final failure = StateError('Consumption failed.');
      final calls = <String>[];

      final orchestrator = AnalyzerOrchestrator([
        _Analyzer('a', calls, consume: () => throw failure),
        _Analyzer('b', calls),
      ]);

      expect(
        () => orchestrator.analyze(observed('/file', 1)),
        throwsA(same(failure)),
      );

      expect(calls, ['a:/file']);
      expect(orchestrator.finalize, throwsStateError);

      expect(
        () => orchestrator.analyze(observed('/other', 2)),
        throwsStateError,
      );
    });

    test('propagates asynchronous consumption failures', () async {
      final failure = StateError('Asynchronous consumption failed.');
      final calls = <String>[];

      final orchestrator = AnalyzerOrchestrator([
        _Analyzer(
          'a',
          calls,
          consume: () async {
            throw failure;
          },
        ),
        _Analyzer('b', calls),
      ]);

      await expectLater(
        Future<void>.sync(() => orchestrator.analyze(observed('/file', 1))),
        throwsA(same(failure)),
      );

      expect(calls, ['a:/file']);
      expect(orchestrator.finalize, throwsStateError);
    });

    test('propagates failures following asynchronous consumption', () async {
      final failure = StateError('Subsequent consumption failed.');
      final calls = <String>[];

      final orchestrator = AnalyzerOrchestrator([
        _Analyzer('a', calls, consume: () async {}),
        _Analyzer('b', calls, consume: () => throw failure),
        _Analyzer('c', calls),
      ]);

      await expectLater(
        Future<void>.sync(() => orchestrator.analyze(observed('/file', 1))),
        throwsA(same(failure)),
      );

      expect(calls, ['a:/file', 'b:/file']);
      expect(orchestrator.finalize, throwsStateError);
    });

    test('failed finalization cannot produce or retry a report', () {
      final failure = StateError('Finalization failed.');
      final calls = <String>[];

      final orchestrator = AnalyzerOrchestrator([
        _Analyzer('a', calls),
        _Analyzer('b', calls, finish: () => throw failure),
        _Analyzer('c', calls),
      ]);

      expect(orchestrator.finalize, throwsA(same(failure)));

      expect(calls, ['a:finalize', 'b:finalize']);

      expect(orchestrator.finalize, throwsStateError);

      expect(
        () => orchestrator.analyze(observed('/late', 1)),
        throwsStateError,
      );
    });

    test('independent executions support identical analyzer types', () {
      final first = AnalyzerOrchestrator([
        LargestFilesAnalyzer(limit: 1),
        LargestFilesAnalyzer(limit: 2),
      ]);

      final second = AnalyzerOrchestrator([LargestFilesAnalyzer()]);

      first.analyze(observed('/first', 1));
      first.analyze(observed('/largest', 2));

      second.analyze(observed('/independent', 3));

      final first_artifacts = first
          .finalize()
          .artifacts_of<LargestFilesArtifact>();

      final second_artifact = second
          .finalize()
          .artifacts_of<LargestFilesArtifact>()
          .single;

      expect(first_artifacts.map((artifact) => artifact.files.length), [1, 2]);

      expect(second_artifact.files.single.path.value, '/independent');
    });

    test('supports an empty analyzer composition', () {
      final orchestrator = AnalyzerOrchestrator([]);

      orchestrator.analyze(observed('/file', 1));

      final report = orchestrator.finalize();

      expect(report.artifacts, isEmpty);
      expect(report.is_complete, isTrue);
    });
  });
}

/// Immutable fixture artifact containing an observation count.
final class _Artifact implements AnalyticalArtifact {
  /// Creates a complete artifact containing [count].
  const _Artifact(this.count);

  /// Number of consumed observations.
  final int count;

  @override
  bool get is_complete => true;
}

/// Instrumented analyzer supporting injected execution behavior.
final class _Analyzer implements Analyzer<_Artifact> {
  /// Creates an analyzer identified by [name].
  ///
  /// [calls] receives ordered consumption and finalization evidence.
  /// [consume] optionally overrides observation completion behavior.
  /// [finish] optionally overrides artifact finalization.
  _Analyzer(this.name, this.calls, {this.consume, this.finish});

  /// [Analyzer] identifier used in execution evidence.
  final String name;

  /// Borrowed execution evidence collection.
  final List<String> calls;

  /// Optional injected consumption behavior.
  final FutureOr<void> Function()? consume;

  /// Optional injected finalization behavior.
  final _Artifact Function()? finish;

  /// Number of received observations.
  int count = 0;

  /// Records [observation] and delegates optional consumption behavior.
  @override
  FutureOr<void> analyze(FilesystemObservation observation) {
    calls.add('$name:${observation.entry?.path.value}');

    count++;

    final callback = consume;

    if (callback != null) {
      return callback();
    }
  }

  /// Records finalization and returns the fixture artifact.
  @override
  _Artifact finalize() {
    calls.add('$name:finalize');

    return finish?.call() ?? _Artifact(count);
  }
}
