import 'package:rudra_scope/rudra_scope.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_traversal/rudra_traversal.dart';
import 'package:test/test.dart';

import 'support/traversal_fixture.dart';

/// Verifies scope-guided traversal and prohibited native operations.
void main() {
  group('FilesystemTraversal selection', () {
    test('explicit empty selection does not enumerate the base', () async {
      final fixture = TraversalFixture({
        '/workspace': FilesystemEntryKind.directory,
        '/workspace/file': FilesystemEntryKind.regularFile,
      });

      final observations = <String>[];

      final result = await FilesystemTraversal(target: fixture).traverse(
        scope: selected_scope(fixture, []),
        on_observation: (observation) {
          observations.add(observation.entry!.path.value);
        },
      );

      expect(observations, isEmpty);
      expect(result.coverage.is_complete, isTrue);

      expect(
        fixture.calls.where((call) => call.startsWith('enumerate:')),
        isEmpty,
      );

      expect(fixture.open_directories, 0);
    });

    test('ignored branches are neither inspected nor opened', () async {
      final fixture = TraversalFixture({
        '/workspace': FilesystemEntryKind.directory,
        '/workspace/projects': FilesystemEntryKind.directory,
        '/workspace/projects/source': FilesystemEntryKind.regularFile,
        '/workspace/projects/cache': FilesystemEntryKind.directory,
        '/workspace/projects/cache/file': FilesystemEntryKind.regularFile,
      });

      final observed = <String>[];

      final result = await FilesystemTraversal(target: fixture).traverse(
        scope: selected_scope(fixture, [
          ScopeSelection.include(TargetPath('/workspace')),
          ScopeSelection.exclude(TargetPath('/workspace/projects/cache')),
        ]),
        on_observation: (observation) {
          observed.add(observation.entry!.path.value);
        },
      );

      expect(observed, [
        '/workspace',
        '/workspace/projects',
        '/workspace/projects/source',
      ]);

      expect(
        fixture.calls,
        isNot(contains('inspect:/workspace/projects/cache')),
      );

      expect(fixture.calls, isNot(contains('open:/workspace/projects/cache')));

      expect(
        fixture.calls,
        isNot(contains('enumerate:/workspace/projects/cache')),
      );

      expect(result.coverage.is_complete, isTrue);
      expect(result.coverage.exclusion_count, 1);
    });

    test(
      're-inclusion reaches descendants without sibling enumeration',
      () async {
        final fixture = TraversalFixture({
          '/workspace': FilesystemEntryKind.directory,
          '/workspace/projects': FilesystemEntryKind.directory,
          '/workspace/projects/frontend': FilesystemEntryKind.directory,
          '/workspace/projects/frontend/app': FilesystemEntryKind.directory,
          '/workspace/projects/frontend/app/main.dart':
              FilesystemEntryKind.regularFile,
          '/workspace/projects/frontend/unselected':
              FilesystemEntryKind.regularFile,
          '/workspace/projects/backend': FilesystemEntryKind.directory,
          '/workspace/downloads': FilesystemEntryKind.directory,
        });

        final observed = <String>[];

        final result = await FilesystemTraversal(target: fixture).traverse(
          scope: selected_scope(fixture, [
            ScopeSelection.exclude(TargetPath('/workspace/projects')),
            ScopeSelection.include(
              TargetPath('/workspace/projects/frontend/app'),
            ),
          ]),
          on_observation: (observation) {
            observed.add(observation.entry!.path.value);
          },
        );

        expect(observed, [
          '/workspace/projects/frontend/app',
          '/workspace/projects/frontend/app/main.dart',
        ]);

        expect(fixture.calls, isNot(contains('enumerate:/workspace')));

        expect(fixture.calls, isNot(contains('enumerate:/workspace/projects')));

        expect(
          fixture.calls,
          isNot(contains('enumerate:/workspace/projects/frontend')),
        );

        expect(
          fixture.calls,
          isNot(contains('inspect:/workspace/projects/backend')),
        );

        expect(
          fixture.calls,
          isNot(contains('inspect:/workspace/projects/frontend/unselected')),
        );

        expect(result.coverage.is_complete, isTrue);
      },
    );

    test('does not visit directly selected branches twice', () async {
      final fixture = TraversalFixture({
        '/workspace': FilesystemEntryKind.directory,
        '/workspace/projects': FilesystemEntryKind.directory,
        '/workspace/projects/app': FilesystemEntryKind.regularFile,
      });

      final observed = <String>[];

      await FilesystemTraversal(target: fixture).traverse(
        scope: selected_scope(fixture, [
          ScopeSelection.include(TargetPath('/workspace')),
          ScopeSelection.exclude(TargetPath('/workspace/projects')),
          ScopeSelection.include(TargetPath('/workspace/projects/app')),
        ]),
        on_observation: (observation) {
          observed.add(observation.entry!.path.value);
        },
      );

      expect(observed, ['/workspace', '/workspace/projects/app']);

      expect(
        fixture.calls
            .where((call) => call == 'inspect:/workspace/projects')
            .length,
        1,
      );
    });

    test('visits nested directories depth-first', () async {
      final fixture = TraversalFixture({
        '/workspace': FilesystemEntryKind.directory,
        '/workspace/first': FilesystemEntryKind.directory,
        '/workspace/first/nested': FilesystemEntryKind.directory,
        '/workspace/first/nested/file': FilesystemEntryKind.regularFile,
        '/workspace/second': FilesystemEntryKind.regularFile,
      });

      final observed = <String>[];

      await FilesystemTraversal(target: fixture).traverse(
        scope: entire_scope(fixture),
        on_observation: (observation) {
          observed.add(observation.entry!.path.value);
        },
      );

      expect(observed, [
        '/workspace',
        '/workspace/first',
        '/workspace/first/nested',
        '/workspace/first/nested/file',
        '/workspace/second',
      ]);
    });

    test('supports regular-file roots', () async {
      final fixture = TraversalFixture({
        '/workspace/file': FilesystemEntryKind.regularFile,
      });

      final observed = <String>[];

      final result = await FilesystemTraversal(target: fixture).traverse(
        scope: entire_scope(fixture, base: '/workspace/file'),
        on_observation: (observation) {
          observed.add(observation.entry!.path.value);
        },
      );

      expect(observed, ['/workspace/file']);
      expect(result.coverage.is_complete, isTrue);
      expect(result.coverage.enumerated_directories, 0);
    });

    test('observes links and special entries without descending', () async {
      final fixture = TraversalFixture({
        '/workspace': FilesystemEntryKind.directory,
        '/workspace/link': FilesystemEntryKind.symbolicLink,
        '/workspace/fifo': FilesystemEntryKind.other,
      });

      final kinds = <FilesystemEntryKind>[];

      final result = await FilesystemTraversal(target: fixture).traverse(
        scope: entire_scope(fixture),
        on_observation: (observation) {
          kinds.add(observation.entry!.kind);
        },
      );

      expect(kinds, [
        FilesystemEntryKind.directory,
        FilesystemEntryKind.symbolicLink,
        FilesystemEntryKind.other,
      ]);

      expect(fixture.calls.where((call) => call.startsWith('open:')), isEmpty);

      expect(result.coverage.is_complete, isTrue);
    });

    test('reports explicitly selected missing descendants', () async {
      final fixture = TraversalFixture({
        '/workspace': FilesystemEntryKind.directory,
      });

      final result = await FilesystemTraversal(target: fixture).traverse(
        scope: selected_scope(fixture, [
          ScopeSelection.include(TargetPath('/workspace/missing/file')),
        ]),
        on_observation: (_) {},
      );

      expect(result.coverage.is_complete, isFalse);

      expect(
        result.coverage.issue_counts[TargetInspectionErrorCode.notFound],
        1,
      );

      expect(fixture.calls, isNot(contains('enumerate:/workspace')));
    });

    test(
      'does not follow a link to reach explicitly selected descendants',
      () async {
        final fixture = TraversalFixture({
          '/workspace': FilesystemEntryKind.directory,
          '/workspace/link': FilesystemEntryKind.symbolicLink,
        });

        final result = await FilesystemTraversal(target: fixture).traverse(
          scope: selected_scope(fixture, [
            ScopeSelection.include(TargetPath('/workspace/link/file')),
          ]),
          on_observation: (_) {},
        );

        expect(result.coverage.is_complete, isFalse);

        expect(
          result.coverage.issue_counts[TargetInspectionErrorCode.notDirectory],
          1,
        );

        expect(fixture.calls, isNot(contains('open:/workspace/link')));
      },
    );
  });
}
