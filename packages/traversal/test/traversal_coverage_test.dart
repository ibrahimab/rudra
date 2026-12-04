import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_traversal/rudra_traversal.dart';
import 'package:test/test.dart';

import 'support/traversal_fixture.dart';

/// Number of injected failures used to verify bounded diagnostics.
const _failure_count = 40;

/// Maximum retained issue samples for the bounded coverage test.
const _sample_limit = 3;

/// Verifies filesystem traversal coverage and failure classification.
void main() {
  group('Traversal coverage', () {
    test('completes an empty directory', () async {
      final fixture = TraversalFixture({
        '/workspace': FilesystemEntryKind.directory,
      });

      final result = await FilesystemTraversal(target: fixture).traverse(
        scope: entire_scope(fixture),
        on_observation: (_) {},
      );

      expect(result.status, TraversalStatus.completed);
      expect(result.coverage.is_complete, isTrue);
      expect(result.coverage.observed_entries, 1);
      expect(result.coverage.enumerated_directories, 1);
    });

    test('excludes foreign filesystem entries without partial coverage',
        () async {
      final fixture = TraversalFixture(
        {
          '/workspace': FilesystemEntryKind.directory,
          '/workspace/mounted': FilesystemEntryKind.directory,
          '/workspace/mounted/file': FilesystemEntryKind.regularFile,
        },
        foreign_paths: {'/workspace/mounted'},
      );

      final result = await FilesystemTraversal(target: fixture).traverse(
        scope: entire_scope(fixture),
        on_observation: (_) {},
      );

      expect(result.coverage.is_complete, isTrue);

      expect(
        result.coverage.exclusion_counts[
          TraversalExclusionReason.filesystemBoundary
        ],
        1,
      );

      expect(
        fixture.calls,
        isNot(contains('open:/workspace/mounted')),
      );
    });

    test('unknown identity reduces coverage and blocks descent', () async {
      final fixture = TraversalFixture(
        {
          '/workspace': FilesystemEntryKind.directory,
          '/workspace/unknown': FilesystemEntryKind.directory,
        },
        unknown_paths: {'/workspace/unknown'},
      );

      final result = await FilesystemTraversal(target: fixture).traverse(
        scope: entire_scope(fixture),
        on_observation: (_) {},
      );

      expect(result.coverage.is_complete, isFalse);

      expect(
        result.coverage.issue_counts[
          TargetInspectionErrorCode.identityUnavailable
        ],
        1,
      );

      expect(
        fixture.calls,
        isNot(contains('open:/workspace/unknown')),
      );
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