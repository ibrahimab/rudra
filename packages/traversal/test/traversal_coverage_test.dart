import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_traversal/rudra_traversal.dart';
import 'package:test/test.dart';

import 'support/traversal_fixture.dart';

/// Number of injected failures used to verify bounded diagnostics.
const _failure_count = 40;

/// Maximum retained issue samples for bounded coverage.
const _sample_limit = 3;

/// Verifies filesystem traversal coverage and failure classification.
void main() {
  group('Traversal coverage', () {
    test('completes an empty directory', () async {
      final fixture = TraversalFixture({
        '/workspace': FilesystemEntryKind.directory,
      });

      final result = await FilesystemTraversal(target: fixture)
          .traverse(scope: entire_scope(fixture), on_observation: (_) {});

      expect(result.status, TraversalStatus.completed);
      expect(result.coverage.is_complete, isTrue);
      expect(result.coverage.observed_entries, 1);
      expect(result.coverage.enumerated_directories, 1);
      expect(fixture.open_directories, 0);
    });

    test(
      'excludes foreign filesystem entries without partial coverage',
      () async {
        final fixture = TraversalFixture(
          {
            '/workspace': FilesystemEntryKind.directory,
            '/workspace/mounted': FilesystemEntryKind.directory,
            '/workspace/mounted/file': FilesystemEntryKind.regularFile,
          },
          foreign_paths: {'/workspace/mounted'},
        );

        final observed = <String>[];

        final result = await FilesystemTraversal(target: fixture).traverse(
          scope: entire_scope(fixture),
          on_observation: (observation) {
            observed.add(observation.entry!.path.value);
          },
        );

        expect(observed, ['/workspace']);
        expect(result.coverage.is_complete, isTrue);

        expect(
          result.coverage.exclusion_counts[TraversalExclusionReason
              .filesystemBoundary],
          1,
        );

        expect(fixture.calls, isNot(contains('open:/workspace/mounted')));

        expect(
          fixture.calls,
          isNot(contains('inspect:/workspace/mounted/file')),
        );
      },
    );

    test('unknown identity reduces coverage and blocks descent', () async {
      final fixture = TraversalFixture(
        {
          '/workspace': FilesystemEntryKind.directory,
          '/workspace/unknown': FilesystemEntryKind.directory,
        },
        unknown_paths: {'/workspace/unknown'},
      );

      final result = await FilesystemTraversal(target: fixture)
          .traverse(scope: entire_scope(fixture), on_observation: (_) {});

      expect(result.coverage.is_complete, isFalse);

      expect(
        result.coverage.issue_counts[TargetInspectionErrorCode
            .identityUnavailable],
        1,
      );

      expect(fixture.calls, isNot(contains('open:/workspace/unknown')));
    });

    test('preserves unaffected branches after inspection failures', () async {
      final fixture = TraversalFixture(
        {
          '/workspace': FilesystemEntryKind.directory,
          '/workspace/restricted': FilesystemEntryKind.directory,
          '/workspace/disappeared': FilesystemEntryKind.regularFile,
          '/workspace/available': FilesystemEntryKind.regularFile,
        },
        inspection_failures: {
          '/workspace/restricted': TargetInspectionErrorCode.permissionDenied,
          '/workspace/disappeared': TargetInspectionErrorCode.notFound,
        },
      );

      final observed = <String>[];

      final result = await FilesystemTraversal(target: fixture).traverse(
        scope: entire_scope(fixture),
        on_observation: (observation) {
          final entry = observation.entry;

          if (entry != null) {
            observed.add(entry.path.value);
          }
        },
      );

      expect(observed, ['/workspace', '/workspace/available']);

      expect(result.status, TraversalStatus.completed);
      expect(result.coverage.is_complete, isFalse);
      expect(result.coverage.issue_count, 2);

      expect(result.coverage.issue_counts, {
        TargetInspectionErrorCode.permissionDenied: 1,
        TargetInspectionErrorCode.notFound: 1,
      });

      expect(fixture.open_directories, 0);
    });

    test('preserves observations preceding an enumeration failure', () async {
      final fixture = TraversalFixture(
        {
          '/workspace': FilesystemEntryKind.directory,
          '/workspace/projects': FilesystemEntryKind.directory,
          '/workspace/projects/first': FilesystemEntryKind.regularFile,
          '/workspace/projects/second': FilesystemEntryKind.regularFile,
          '/workspace/available': FilesystemEntryKind.regularFile,
        },
        enumeration_fail_after: {'/workspace/projects': 1},
      );

      final observed = <String>[];

      final result = await FilesystemTraversal(target: fixture).traverse(
        scope: entire_scope(fixture),
        on_observation: (observation) {
          final entry = observation.entry;

          if (entry != null) {
            observed.add(entry.path.value);
          }
        },
      );

      expect(observed, [
        '/workspace',
        '/workspace/projects',
        '/workspace/projects/first',
        '/workspace/available',
      ]);

      expect(result.coverage.is_complete, isFalse);
      expect(result.coverage.enumerated_directories, 1);
      expect(result.coverage.issue_count, 1);

      expect(
        result.coverage.issue_samples.single.operation,
        TargetInspectionOperation.listDirectory,
      );

      expect(fixture.open_directories, 0);
    });

    test('continues unaffected branches after directory replacement', () async {
      final fixture = TraversalFixture(
        {
          '/workspace': FilesystemEntryKind.directory,
          '/workspace/replaced': FilesystemEntryKind.directory,
          '/workspace/replaced/file': FilesystemEntryKind.regularFile,
          '/workspace/available': FilesystemEntryKind.regularFile,
        },
        open_failures: {
          '/workspace/replaced': TargetInspectionErrorCode.identityChanged,
        },
      );

      final observed = <String>[];

      final result = await FilesystemTraversal(target: fixture).traverse(
        scope: entire_scope(fixture),
        on_observation: (observation) {
          final entry = observation.entry;

          if (entry != null) {
            observed.add(entry.path.value);
          }
        },
      );

      expect(observed, [
        '/workspace',
        '/workspace/replaced',
        '/workspace/available',
      ]);

      expect(result.coverage.is_complete, isFalse);

      expect(
        result.coverage.issue_counts[TargetInspectionErrorCode.identityChanged],
        1,
      );

      expect(
        fixture.calls,
        isNot(contains('inspect:/workspace/replaced/file')),
      );

      expect(fixture.open_directories, 0);
    });

    test('retains aggregate failures with bounded diagnostics', () async {
      final fixture = TraversalFixture(
        {
          '/workspace': FilesystemEntryKind.directory,
          for (var index = 0; index < _failure_count; index++)
            '/workspace/file-$index': FilesystemEntryKind.regularFile,
        },
        inspection_failures: {
          for (var index = 0; index < _failure_count; index++)
            '/workspace/file-$index':
                TargetInspectionErrorCode.permissionDenied,
        },
      );

      var delivered_issues = 0;

      final result = await FilesystemTraversal(target: fixture).traverse(
        scope: entire_scope(fixture),
        policy: TraversalPolicy(diagnostic_limit: _sample_limit),
        on_observation: (observation) {
          if (observation.issue != null) {
            delivered_issues++;
          }
        },
      );

      expect(result.coverage.is_complete, isFalse);
      expect(result.coverage.issue_count, _failure_count);
      expect(result.coverage.issue_samples.length, _sample_limit);
      expect(delivered_issues, _failure_count);

      expect(
        result.coverage.issue_counts[TargetInspectionErrorCode
            .permissionDenied],
        _failure_count,
      );
    });

    test(
      'zero retained diagnostics does not imply complete coverage',
      () async {
        final fixture = TraversalFixture(
          {
            '/workspace': FilesystemEntryKind.directory,
            '/workspace/restricted': FilesystemEntryKind.regularFile,
          },
          inspection_failures: {
            '/workspace/restricted': TargetInspectionErrorCode.permissionDenied,
          },
        );

        final result = await FilesystemTraversal(target: fixture).traverse(
          scope: entire_scope(fixture),
          policy: TraversalPolicy(diagnostic_limit: 0),
          on_observation: (_) {},
        );

        expect(result.coverage.issue_samples, isEmpty);
        expect(result.coverage.issue_count, 1);
        expect(result.coverage.is_complete, isFalse);
      },
    );

    test('coverage collections are immutable', () async {
      final fixture = TraversalFixture({
        '/workspace': FilesystemEntryKind.directory,
      });

      final result = await FilesystemTraversal(target: fixture)
          .traverse(scope: entire_scope(fixture), on_observation: (_) {});

      final coverage = result.coverage;

      expect(
        () => coverage.issue_counts[TargetInspectionErrorCode.ioFailure] = 1,
        throwsUnsupportedError,
      );

      expect(
        () => coverage.exclusion_counts[TraversalExclusionReason.selection] = 1,
        throwsUnsupportedError,
      );

      expect(() => coverage.issue_samples.clear(), throwsUnsupportedError);

      expect(() => coverage.exclusion_samples.clear(), throwsUnsupportedError);
    });

    test(
      'rejects a missing base instead of reporting empty coverage',
      () async {
        final fixture = TraversalFixture({});

        await expectLater(
          FilesystemTraversal(target: fixture).traverse(
            scope: entire_scope(fixture),
            on_observation: (_) {
              fail('An invalid root must not produce observations.');
            },
          ),
          throwsA(
            isA<TargetInspectionException>().having(
              (error) => error.code,
              'code',
              TargetInspectionErrorCode.notFound,
            ),
          ),
        );

        expect(fixture.open_directories, 0);
      },
    );

    test('rejects a base with unavailable filesystem identity', () async {
      final fixture = TraversalFixture(
        {'/workspace': FilesystemEntryKind.directory},
        unknown_paths: {'/workspace'},
      );

      await expectLater(
        FilesystemTraversal(target: fixture)
            .traverse(scope: entire_scope(fixture), on_observation: (_) {}),
        throwsA(
          isA<TargetInspectionException>().having(
            (error) => error.code,
            'code',
            TargetInspectionErrorCode.identityUnavailable,
          ),
        ),
      );

      expect(fixture.open_directories, 0);
    });
  });
}
