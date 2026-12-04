import 'dart:async';

import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_traversal/rudra_traversal.dart';
import 'package:test/test.dart';

import 'support/traversal_fixture.dart';

/// Number of sibling directories in the wide traversal fixture.
const _wide_directory_count = 128;

/// Depth of the nested directory fixture.
const _deep_directory_count = 32;

/// Verifies traversal cancellation, resource limits and disposal.
void main() {
  group('Traversal lifecycle', () {
    test('releases completed sibling resources incrementally', () async {
      final fixture = TraversalFixture({
        '/workspace': FilesystemEntryKind.directory,
        for (var index = 0; index < _wide_directory_count; index++)
          '/workspace/directory-$index': FilesystemEntryKind.directory,
      });

      final result = await FilesystemTraversal(target: fixture).traverse(
        scope: entire_scope(fixture),
        policy: TraversalPolicy(
          resources: TraversalResourceBudget(max_open_directories: 2),
        ),
        on_observation: (_) {},
      );

      expect(result.coverage.is_complete, isTrue);

      expect(result.coverage.enumerated_directories, _wide_directory_count + 1);

      expect(fixture.peak_open_directories, 2);
      expect(fixture.open_directories, 0);
    });

    test('enforces directory resource limits in deeply nested trees', () async {
      final entries = {'/workspace': FilesystemEntryKind.directory};

      var path = '/workspace';

      for (var index = 0; index < _deep_directory_count; index++) {
        path = '$path/directory-$index';
        entries[path] = FilesystemEntryKind.directory;
      }

      final fixture = TraversalFixture(entries);

      final result = await FilesystemTraversal(target: fixture).traverse(
        scope: entire_scope(fixture),
        policy: TraversalPolicy(
          resources: TraversalResourceBudget(max_open_directories: 4),
        ),
        on_observation: (_) {},
      );

      expect(result.status, TraversalStatus.completed);
      expect(result.coverage.is_complete, isFalse);

      expect(
        result.coverage.issue_counts[TargetInspectionErrorCode
            .resourceBudgetExceeded],
        1,
      );

      expect(fixture.peak_open_directories, 4);
      expect(fixture.open_directories, 0);
    });

    test('enforces the independent directory depth limit', () async {
      final fixture = TraversalFixture({
        '/workspace': FilesystemEntryKind.directory,
        '/workspace/first': FilesystemEntryKind.directory,
        '/workspace/first/second': FilesystemEntryKind.directory,
        '/workspace/first/second/file': FilesystemEntryKind.regularFile,
      });

      final result = await FilesystemTraversal(target: fixture).traverse(
        scope: entire_scope(fixture),
        policy: TraversalPolicy(
          resources: TraversalResourceBudget(
            max_open_directories: 16,
            max_directory_depth: 1,
          ),
        ),
        on_observation: (_) {},
      );

      expect(result.coverage.is_complete, isFalse);

      expect(
        result.coverage.issue_counts[TargetInspectionErrorCode
            .resourceBudgetExceeded],
        1,
      );

      expect(fixture.calls, isNot(contains('open:/workspace/first/second')));

      expect(fixture.peak_open_directories, 2);
      expect(fixture.open_directories, 0);
    });

    test('rejects invalid resource configuration', () {
      expect(
        () => TraversalResourceBudget(max_open_directories: 0),
        throwsArgumentError,
      );

      expect(
        () => TraversalResourceBudget(max_directory_depth: -1),
        throwsArgumentError,
      );

      expect(() => TraversalPolicy(diagnostic_limit: -1), throwsArgumentError);

      expect(() => TraversalPolicy(yield_interval: 0), throwsArgumentError);
    });

    test('cancellation before execution acquires no resources', () async {
      final fixture = TraversalFixture({
        '/workspace': FilesystemEntryKind.directory,
      });

      final cancellation = TraversalCancellation()..request();

      final result = await FilesystemTraversal(target: fixture).traverse(
        scope: entire_scope(fixture),
        cancellation: cancellation,
        on_observation: (_) {
          fail('Cancelled traversal must not emit observations.');
        },
      );

      expect(result.status, TraversalStatus.cancelled);
      expect(result.coverage.is_complete, isFalse);
      expect(result.established_base, isNull);
      expect(fixture.calls, isEmpty);
      expect(fixture.open_directories, 0);
    });

    test(
      'cancellation releases active directories in dependency order',
      () async {
        final fixture = TraversalFixture({
          '/workspace': FilesystemEntryKind.directory,
          '/workspace/projects': FilesystemEntryKind.directory,
          '/workspace/projects/first': FilesystemEntryKind.regularFile,
          '/workspace/projects/second': FilesystemEntryKind.regularFile,
          '/workspace/available': FilesystemEntryKind.regularFile,
        });

        final cancellation = TraversalCancellation();

        final result = await FilesystemTraversal(target: fixture).traverse(
          scope: entire_scope(fixture),
          cancellation: cancellation,
          on_observation: (observation) {
            if (observation.entry?.path.value == '/workspace/projects/first') {
              cancellation.request();
            }
          },
        );

        expect(result.status, TraversalStatus.cancelled);
        expect(result.coverage.is_complete, isFalse);
        expect(result.coverage.observed_entries, 3);

        expect(
          fixture.calls,
          isNot(contains('inspect:/workspace/projects/second')),
        );

        expect(fixture.calls, isNot(contains('inspect:/workspace/available')));

        expect(fixture.calls.where((call) => call.startsWith('dispose:')), [
          'dispose:/workspace/projects',
          'dispose:/workspace',
        ]);

        expect(fixture.open_directories, 0);
      },
    );

    test('event-loop yielding permits asynchronous cancellation', () async {
      final fixture = TraversalFixture({
        '/workspace': FilesystemEntryKind.directory,
        '/workspace/file': FilesystemEntryKind.regularFile,
      });

      final cancellation = TraversalCancellation();

      final result = await FilesystemTraversal(target: fixture).traverse(
        scope: entire_scope(fixture),
        policy: TraversalPolicy(yield_interval: 1),
        cancellation: cancellation,
        on_observation: (observation) {
          if (observation.entry?.path.value == '/workspace') {
            Timer.run(cancellation.request);
          }
        },
      );

      expect(result.status, TraversalStatus.cancelled);

      expect(fixture.calls, isNot(contains('inspect:/workspace/file')));

      expect(fixture.open_directories, 0);
    });

    test('awaits observation consumption before advancing traversal', () async {
      final fixture = TraversalFixture({
        '/workspace': FilesystemEntryKind.directory,
        '/workspace/file': FilesystemEntryKind.regularFile,
      });

      final entered = Completer<void>();
      final release = Completer<void>();

      final execution = FilesystemTraversal(target: fixture).traverse(
        scope: entire_scope(fixture),
        on_observation: (observation) async {
          if (observation.entry?.path.value == '/workspace') {
            entered.complete();
            await release.future;
          }
        },
      );

      try {
        await entered.future;

        expect(fixture.calls, isNot(contains('enumerate:/workspace')));

        expect(fixture.calls, isNot(contains('inspect:/workspace/file')));
      } finally {
        release.complete();
      }

      final result = await execution;

      expect(result.coverage.is_complete, isTrue);
      expect(result.coverage.observed_entries, 2);
      expect(fixture.open_directories, 0);
    });

    test('consumer failure releases all acquired resources', () async {
      final fixture = TraversalFixture({
        '/workspace': FilesystemEntryKind.directory,
        '/workspace/projects': FilesystemEntryKind.directory,
        '/workspace/projects/file': FilesystemEntryKind.regularFile,
      });

      final failure = StateError('Observation consumer failed.');

      await expectLater(
        FilesystemTraversal(target: fixture).traverse(
          scope: entire_scope(fixture),
          on_observation: (observation) {
            if (observation.entry?.path.value == '/workspace/projects/file') {
              throw failure;
            }
          },
        ),
        throwsA(same(failure)),
      );

      expect(fixture.open_directories, 0);
      expect(fixture.root_disposal_attempted, isTrue);
    });

    test('disposal failure prevents successful completion', () async {
      final fixture = TraversalFixture(
        {
          '/workspace': FilesystemEntryKind.directory,
          '/workspace/projects': FilesystemEntryKind.directory,
        },
        disposal_failures: {'/workspace/projects'},
      );

      await expectLater(
        FilesystemTraversal(target: fixture)
            .traverse(scope: entire_scope(fixture), on_observation: (_) {}),
        throwsA(
          isA<TraversalDisposalException>().having(
            (error) => error.failures.length,
            'disposal failures',
            1,
          ),
        ),
      );

      expect(fixture.root_disposal_attempted, isTrue);
      expect(fixture.calls, contains('dispose:/workspace'));
    });

    test('disposal failure prevents successful cancellation', () async {
      final fixture = TraversalFixture(
        {
          '/workspace': FilesystemEntryKind.directory,
          '/workspace/projects': FilesystemEntryKind.directory,
          '/workspace/projects/file': FilesystemEntryKind.regularFile,
        },
        disposal_failures: {'/workspace/projects'},
      );

      final cancellation = TraversalCancellation();

      await expectLater(
        FilesystemTraversal(target: fixture).traverse(
          scope: entire_scope(fixture),
          cancellation: cancellation,
          on_observation: (observation) {
            if (observation.entry?.path.value == '/workspace/projects/file') {
              cancellation.request();
            }
          },
        ),
        throwsA(isA<TraversalDisposalException>()),
      );

      expect(fixture.root_disposal_attempted, isTrue);
    });

    test('preserves consumer failure alongside disposal failures', () async {
      final fixture = TraversalFixture(
        {
          '/workspace': FilesystemEntryKind.directory,
          '/workspace/projects': FilesystemEntryKind.directory,
          '/workspace/projects/file': FilesystemEntryKind.regularFile,
        },
        disposal_failures: {'/workspace/projects', '/workspace'},
      );

      final failure = StateError('Observation consumer failed.');

      await expectLater(
        FilesystemTraversal(target: fixture).traverse(
          scope: entire_scope(fixture),
          on_observation: (observation) {
            if (observation.entry?.path.value == '/workspace/projects/file') {
              throw failure;
            }
          },
        ),
        throwsA(
          isA<TraversalDisposalException>()
              .having(
                (error) => error.execution_error,
                'original execution failure',
                same(failure),
              )
              .having(
                (error) => error.failures.length,
                'disposal failure count',
                2,
              ),
        ),
      );

      expect(fixture.root_disposal_attempted, isTrue);
    });
  });
}
