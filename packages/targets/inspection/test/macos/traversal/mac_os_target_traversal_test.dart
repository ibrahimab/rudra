@TestOn('mac-os')
library;

import 'dart:io';

import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_target_inspection/rudra_target_inspection.dart';
import 'package:test/test.dart';

/// Directory resource budget for ordinary native tests.
const _directory_budget = 16;

/// Matches a typed native traversal inspection failure.
Matcher _failure(TargetInspectionErrorCode code) {
  return isA<TargetInspectionException>().having(
    (error) => error.code,
    'code',
    code,
  );
}

/// Verifies portable traversal contracts against native macOS behavior.
void main() {
  group('MacOsTargetTraversal', () {
    late Directory fixture;
    late TargetTraversal target;

    setUp(() async {
      fixture = await Directory.systemTemp.createTemp(
        'rudra_native_traversal_',
      );

      target = MacOsTargetTraversal();
    });

    tearDown(() async {
      await fixture.delete(recursive: true);
    });

    test('establishes a verified directory root', () async {
      final path = TargetPath(fixture.path);

      final root = await target.establish_root(
        path,
        directory_budget: _directory_budget,
      );

      try {
        expect(root.requested_path.value, path.value);
        expect(root.entry.kind, FilesystemEntryKind.directory);
        expect(root.entry.metadata.identity, isNotNull);
        expect(root.directory, isNotNull);
        expect(root.directory_resources, 2);

        await root.verify();

        expect(await root.directory!.next_name(), isNull);
      } finally {
        await root.dispose();
      }
    });

    test('establishes a regular-file root without enumeration', () async {
      final file = File('${fixture.path}/example.txt');

      await file.writeAsString('Rudra');

      final root = await target.establish_root(
        TargetPath(file.path),
        directory_budget: _directory_budget,
      );

      try {
        expect(root.entry.kind, FilesystemEntryKind.regularFile);
        expect(root.entry.metadata.logical_size_bytes, 5);
        expect(root.entry.metadata.identity, isNotNull);
        expect(root.directory, isNull);

        await root.verify();
      } finally {
        await root.dispose();
      }
    });

    test('rejects a final symbolic-link root', () async {
      final directory = await Directory('${fixture.path}/actual').create();

      final link = Link('${fixture.path}/shortcut');

      await link.create(directory.path);

      await expectLater(
        target.establish_root(
          TargetPath(link.path),
          directory_budget: _directory_budget,
        ),
        throwsA(_failure(TargetInspectionErrorCode.unsupportedRootKind)),
      );
    });

    test('rejects dangling symbolic-link roots', () async {
      final link = Link('${fixture.path}/dangling');

      await link.create('missing');

      await expectLater(
        target.establish_root(
          TargetPath(link.path),
          directory_budget: _directory_budget,
        ),
        throwsA(_failure(TargetInspectionErrorCode.unsupportedRootKind)),
      );
    });

    test('rejects nonexistent roots', () async {
      await expectLater(
        target.establish_root(
          TargetPath('${fixture.path}/missing'),
          directory_budget: _directory_budget,
        ),
        throwsA(_failure(TargetInspectionErrorCode.notFound)),
      );
    });

    test('rejects relative and ambiguous root paths', () async {
      for (final value in [
        'relative/path',
        '${fixture.path}/',
        '${fixture.path}/../other',
      ]) {
        await expectLater(
          target.establish_root(
            TargetPath(value),
            directory_budget: _directory_budget,
          ),
          throwsA(_failure(TargetInspectionErrorCode.invalidPath)),
        );
      }
    });

    test('resolves ancestor links but preserves requested spelling', () async {
      final actual = await Directory('${fixture.path}/actual').create();

      final child = await Directory('${actual.path}/child').create();

      final alias = Link('${fixture.path}/alias');

      await alias.create(actual.path);

      final requested = TargetPath('${alias.path}/child');

      final root = await target.establish_root(
        requested,
        directory_budget: _directory_budget,
      );

      try {
        expect(root.requested_path.value, requested.value);
        expect(root.entry.path.value, requested.value);

        expect(root.established_path.value, await child.resolveSymbolicLinks());

        await root.verify();
      } finally {
        await root.dispose();
      }
    });

    test(
      'acquires selected children without enumerating their parent',
      () async {
        final projects = await Directory('${fixture.path}/projects').create();

        await File('${projects.path}/source.txt').writeAsString('Rudra');

        final root = await target.establish_root(
          TargetPath(fixture.path),
          directory_budget: _directory_budget,
        );

        try {
          final directory = root.directory!;

          final observed = await directory.inspect_child('projects');

          final child = await directory.open_directory(
            'projects',
            expected: observed,
          );

          try {
            expect(child.entry.metadata.identity, observed.metadata.identity);

            expect(await child.next_name(), 'source.txt');
            expect(await child.next_name(), isNull);
          } finally {
            await child.dispose();
          }
        } finally {
          await root.dispose();
        }
      },
    );

    test('rejects directory replacement before acquisition', () async {
      final directory = await Directory('${fixture.path}/projects').create();

      final root = await target.establish_root(
        TargetPath(fixture.path),
        directory_budget: _directory_budget,
      );

      try {
        final observed = await root.directory!.inspect_child('projects');

        // Retain the original directory so its identity cannot
        // be immediately reused for the replacement fixture.
        await directory.rename('${fixture.path}/original');

        await Directory('${fixture.path}/projects').create();

        await expectLater(
          root.directory!.open_directory('projects', expected: observed),
          throwsA(_failure(TargetInspectionErrorCode.identityChanged)),
        );
      } finally {
        await root.dispose();
      }
    });

    test('rejects substitution with a symbolic link before descent', () async {
      final directory = await Directory('${fixture.path}/projects').create();

      final destination = await Directory('${fixture.path}/destination')
          .create();

      final root = await target.establish_root(
        TargetPath(fixture.path),
        directory_budget: _directory_budget,
      );

      try {
        final observed = await root.directory!.inspect_child('projects');

        await directory.rename('${fixture.path}/original');

        await Link('${fixture.path}/projects').create(destination.path);

        await expectLater(
          root.directory!.open_directory('projects', expected: observed),
          throwsA(_failure(TargetInspectionErrorCode.identityChanged)),
        );
      } finally {
        await root.dispose();
      }
    });

    test('detects changed directory ancestry after acquisition', () async {
      final directory = await Directory('${fixture.path}/projects').create();

      await File('${directory.path}/source.txt').writeAsString('Rudra');

      final root = await target.establish_root(
        TargetPath(fixture.path),
        directory_budget: _directory_budget,
      );

      try {
        final observed = await root.directory!.inspect_child('projects');

        final opened = await root.directory!.open_directory(
          'projects',
          expected: observed,
        );

        try {
          await directory.rename('${fixture.path}/moved');

          await Directory('${fixture.path}/projects').create();

          await expectLater(
            opened.inspect_child('source.txt'),
            throwsA(_failure(TargetInspectionErrorCode.identityChanged)),
          );
        } finally {
          await opened.dispose();
        }
      } finally {
        await root.dispose();
      }
    });

    test('detects disappearance of an immediate entry', () async {
      final file = File('${fixture.path}/disappearing.txt');

      await file.writeAsString('Rudra');

      final root = await target.establish_root(
        TargetPath(fixture.path),
        directory_budget: _directory_budget,
      );

      try {
        expect(await root.directory!.next_name(), 'disappearing.txt');

        await file.delete();

        await expectLater(
          root.directory!.inspect_child('disappearing.txt'),
          throwsA(_failure(TargetInspectionErrorCode.notFound)),
        );

        await root.verify();
      } finally {
        await root.dispose();
      }
    });

    test('verifies exact declaration spelling without enumeration', () async {
      await Directory('${fixture.path}/Projects').create();

      final root = await target.establish_root(
        TargetPath(fixture.path),
        directory_budget: _directory_budget,
      );

      try {
        await root.directory!.verify_declared_names([
          'Projects',
          'nonexistent',
        ]);

        expect(await root.directory!.next_name(), 'Projects');
      } finally {
        await root.dispose();
      }
    });

    test('rejects case-equivalent declaration aliases', () async {
      await Directory('${fixture.path}/Projects').create();

      if (!await Directory('${fixture.path}/projects').exists()) {
        markTestSkipped('Requires a case-insensitive filesystem.');
        return;
      }

      final root = await target.establish_root(
        TargetPath(fixture.path),
        directory_budget: _directory_budget,
      );

      try {
        await expectLater(
          root.directory!.verify_declared_names(['projects']),
          throwsA(_failure(TargetInspectionErrorCode.ambiguousPath)),
        );
      } finally {
        await root.dispose();
      }
    });

    test('enforces the budget during native root establishment', () async {
      await expectLater(
        target.establish_root(TargetPath(fixture.path), directory_budget: 1),
        throwsA(_failure(TargetInspectionErrorCode.resourceBudgetExceeded)),
      );

      // A failed establishment must not invalidate the target
      // capability or prevent a subsequent independent operation.
      final root = await target.establish_root(
        TargetPath(fixture.path),
        directory_budget: _directory_budget,
      );

      await root.dispose();
    });

    test('successful native root disposal is idempotent', () async {
      final root = await target.establish_root(
        TargetPath(fixture.path),
        directory_budget: _directory_budget,
      );

      await root.dispose();
      await root.dispose();

      await expectLater(root.verify(), throwsStateError);
    });
  });
}
