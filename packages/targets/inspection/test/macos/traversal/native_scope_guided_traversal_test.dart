@TestOn('mac-os')
library;

import 'dart:io';

import 'package:rudra_scope/rudra_scope.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_target_inspection/rudra_target_inspection.dart';
import 'package:rudra_traversal/rudra_traversal.dart';
import 'package:rudra_tree_shaking/rudra_tree_shaking.dart';
import 'package:test/test.dart';

/// Verifies scope-guided traversal against actual macOS filesystems.
void main() {
  group('Native scope-guided traversal', () {
    late Directory fixture;
    late ScopeComposer composer;
    late FilesystemTraversal traversal;

    const shaker = TreeShaker();

    setUp(() async {
      fixture = await Directory.systemTemp.createTemp(
        'rudra_scope_guided_traversal_',
      );

      final target = MacOsTargetTraversal();

      composer = ScopeComposer(path_semantics: target.path_semantics);

      traversal = FilesystemTraversal(target: target);
    });

    tearDown(() async {
      await fixture.delete(recursive: true);
    });

    test('traverses a nested filesystem incrementally', () async {
      final projects = await Directory('${fixture.path}/projects').create();

      final source = File('${projects.path}/source.txt');

      await source.writeAsString('Rudra');

      final scope = shaker.shake(
        composer.entire(base: TargetPath(fixture.path)),
      );

      final observed = <String>[];

      final result = await traversal.traverse(
        scope: scope,
        on_observation: (observation) {
          observed.add(observation.entry!.path.value);
        },
      );

      expect(observed, [fixture.path, projects.path, source.path]);

      expect(result.coverage.is_complete, isTrue);
      expect(result.coverage.observed_entries, 3);
      expect(result.coverage.enumerated_directories, 2);
    });

    test('ignores explicitly excluded directory branches', () async {
      final projects = await Directory('${fixture.path}/projects').create();

      final cache = await Directory('${projects.path}/cache').create();

      final source = File('${projects.path}/source.txt');

      await source.writeAsString('Rudra');

      await File('${cache.path}/ignored.txt').writeAsString('Ignored');

      final scope = shaker.shake(
        composer
            .compose(base: TargetPath(fixture.path))
            .include(TargetPath(fixture.path))
            .exclude(TargetPath(cache.path))
            .build(),
      );

      final observed = <String>[];

      final result = await traversal.traverse(
        scope: scope,
        on_observation: (observation) {
          observed.add(observation.entry!.path.value);
        },
      );

      expect(observed, [fixture.path, projects.path, source.path]);

      expect(result.coverage.is_complete, isTrue);

      expect(
        result.coverage.exclusion_counts[TraversalExclusionReason.selection],
        1,
      );
    });

    test('re-includes a descendant without including siblings', () async {
      final projects = await Directory('${fixture.path}/projects').create();

      final frontend = await Directory('${projects.path}/frontend').create();

      final app = await Directory('${frontend.path}/app').create();

      final source = File('${app.path}/source.txt');

      await source.writeAsString('Rudra');

      await Directory('${projects.path}/backend').create();
      await Directory('${frontend.path}/unselected').create();

      final scope = shaker.shake(
        composer
            .compose(base: TargetPath(fixture.path))
            .exclude(TargetPath(projects.path))
            .include(TargetPath(app.path))
            .build(),
      );

      final observed = <String>[];

      final result = await traversal.traverse(
        scope: scope,
        on_observation: (observation) {
          observed.add(observation.entry!.path.value);
        },
      );

      expect(observed, [app.path, source.path]);

      expect(result.coverage.is_complete, isTrue);

      // Only the included directory should have been enumerated.
      expect(result.coverage.enumerated_directories, 1);
    });

    test('does not follow symbolic-link cycles', () async {
      final projects = await Directory('${fixture.path}/projects').create();

      final cycle = Link('${projects.path}/cycle');

      await cycle.create(fixture.path);

      final scope = shaker.shake(
        composer.entire(base: TargetPath(fixture.path)),
      );

      final observed = <FilesystemEntry>[];

      final result = await traversal.traverse(
        scope: scope,
        on_observation: (observation) {
          observed.add(observation.entry!);
        },
      );

      expect(observed.map((entry) => entry.path.value), [
        fixture.path,
        projects.path,
        cycle.path,
      ]);

      expect(observed.last.kind, FilesystemEntryKind.symbolicLink);

      expect(result.coverage.is_complete, isTrue);
      expect(result.coverage.enumerated_directories, 2);
    });

    test('observes special entries without opening their contents', () async {
      final fifo_path = '${fixture.path}/named-pipe';

      final creation = await Process.run('/usr/bin/mkfifo', [fifo_path]);

      expect(creation.exitCode, 0, reason: creation.stderr.toString());

      final observed = <FilesystemEntry>[];

      final result = await traversal.traverse(
        scope: shaker.shake(composer.entire(base: TargetPath(fixture.path))),
        on_observation: (observation) {
          observed.add(observation.entry!);
        },
      );

      expect(observed.length, 2);
      expect(observed.last.path.value, fifo_path);
      expect(observed.last.kind, FilesystemEntryKind.other);
      expect(result.coverage.is_complete, isTrue);
    });

    test('rejects aliases that could bypass an explicit exclusion', () async {
      final cache = await Directory('${fixture.path}/Cache').create();

      final alias_path = '${fixture.path}/cache';

      if (!await Directory(alias_path).exists()) {
        markTestSkipped('Requires a case-insensitive filesystem.');
        return;
      }

      await File('${cache.path}/ignored.txt').writeAsString('Ignored');

      final scope = shaker.shake(
        composer
            .compose(base: TargetPath(fixture.path))
            .include(TargetPath(fixture.path))
            .exclude(TargetPath(alias_path))
            .build(),
      );

      final observed = <String>[];

      final result = await traversal.traverse(
        scope: scope,
        on_observation: (observation) {
          final entry = observation.entry;

          if (entry != null) {
            observed.add(entry.path.value);
          }
        },
      );

      expect(observed, [fixture.path]);
      expect(result.coverage.is_complete, isFalse);

      expect(
        result.coverage.issue_counts[TargetInspectionErrorCode.ambiguousPath],
        1,
      );
    });

    test('rejects Unicode-equivalent declaration aliases', () async {
      const composed_name = 'caf\u00e9';
      const decomposed_name = 'cafe\u0301';

      await Directory('${fixture.path}/$composed_name').create();

      final stored_path = await fixture.list().single;
      final stored_name = stored_path.path.split('/').last;

      expect(stored_name, anyOf(composed_name, decomposed_name));

      final alias_name = stored_name == composed_name
          ? decomposed_name
          : composed_name;

      final alias_path = '${fixture.path}/$alias_name';

      if (!await Directory(alias_path).exists()) {
        markTestSkipped('Requires a Unicode-equivalent filename lookup.');
        return;
      }

      final scope = shaker.shake(
        composer
            .compose(base: TargetPath(fixture.path))
            .include(TargetPath(fixture.path))
            .exclude(TargetPath(alias_path))
            .build(),
      );

      final observed = <String>[];

      final result = await traversal.traverse(
        scope: scope,
        on_observation: (observation) {
          final entry = observation.entry;

          if (entry != null) {
            observed.add(entry.path.value);
          }
        },
      );

      expect(observed, [fixture.path]);
      expect(result.coverage.is_complete, isFalse);

      expect(
        result.coverage.issue_counts[TargetInspectionErrorCode.ambiguousPath],
        1,
      );
    });

    test('preserves unaffected observations after denied descent', () async {
      final restricted = await Directory('${fixture.path}/restricted').create();

      final available = File('${fixture.path}/available.txt');

      await available.writeAsString('Available');

      await File('${restricted.path}/private.txt').writeAsString('Private');

      final restriction = await Process.run('/bin/chmod', [
        '000',
        restricted.path,
      ]);

      expect(restriction.exitCode, 0);

      try {
        try {
          await restricted.list().toList();

          markTestSkipped(
            'Effective user can enumerate the restricted directory.',
          );
          return;
        } on FileSystemException {
          // Confirm the fixture actually denies enumeration.
        }

        final observed = <String>[];

        final result = await traversal.traverse(
          scope: shaker.shake(composer.entire(base: TargetPath(fixture.path))),
          on_observation: (observation) {
            final entry = observation.entry;

            if (entry != null) {
              observed.add(entry.path.value);
            }
          },
        );

        expect(observed, contains(available.path));

        expect(observed, isNot(contains('${restricted.path}/private.txt')));

        expect(result.coverage.is_complete, isFalse);

        expect(
          result.coverage.issue_counts[TargetInspectionErrorCode
              .permissionDenied],
          greaterThanOrEqualTo(1),
        );
      } finally {
        // Restore only the permissions of our disposable fixture.
        final restoration = await Process.run('/bin/chmod', [
          '700',
          restricted.path,
        ]);

        expect(restoration.exitCode, 0);
      }
    });

    test('cooperatively cancels native traversal', () async {
      final projects = await Directory('${fixture.path}/projects').create();

      await File('${projects.path}/first.txt').writeAsString('First');
      await File('${projects.path}/second.txt').writeAsString('Second');

      final cancellation = TraversalCancellation();

      final scope = shaker.shake(
        composer.entire(base: TargetPath(fixture.path)),
      );

      final result = await traversal.traverse(
        scope: scope,
        cancellation: cancellation,
        on_observation: (observation) {
          if (observation.entry?.kind == FilesystemEntryKind.regularFile) {
            cancellation.request();
          }
        },
      );

      expect(result.status, TraversalStatus.cancelled);
      expect(result.coverage.is_complete, isFalse);
      expect(result.coverage.observed_entries, 3);

      // An independent traversal must remain available following
      // cancellation and confirmed native resource disposal.
      final subsequent = await traversal.traverse(
        scope: scope,
        on_observation: (_) {},
      );

      expect(subsequent.status, TraversalStatus.completed);
      expect(subsequent.coverage.is_complete, isTrue);
      expect(subsequent.coverage.observed_entries, 4);
    });

    test(
      'accounts for supporting native root descriptors in the budget',
      () async {
        final child = await Directory('${fixture.path}/child').create();

        await File('${child.path}/source.txt').writeAsString('Rudra');

        final result = await traversal.traverse(
          scope: shaker.shake(composer.entire(base: TargetPath(fixture.path))),
          policy: TraversalPolicy(
            resources: TraversalResourceBudget(max_open_directories: 2),
          ),
          on_observation: (_) {},
        );

        expect(result.coverage.is_complete, isFalse);

        expect(
          result.coverage.issue_counts[TargetInspectionErrorCode
              .resourceBudgetExceeded],
          1,
        );

        expect(result.coverage.observed_entries, 2);
        expect(result.coverage.enumerated_directories, 1);
      },
    );
  });
}
