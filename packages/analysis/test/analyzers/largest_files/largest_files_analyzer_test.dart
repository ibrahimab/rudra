import 'dart:math';

import 'package:rudra_analysis/rudra_analysis.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_target_contracts/rudra_target_observation.dart';
import 'package:test/test.dart';

import '../../support/observations.dart';

/// Exercises bounded ranking, observation filtering and unavailable logical
/// sizes.
void main() {
  group('LargestFilesAnalyzer', () {
    test('defaults to ten candidates', () {
      expect(LargestFilesAnalyzer().limit, 10);
    });

    test('rejects nonpositive limits', () {
      expect(() => LargestFilesAnalyzer(limit: 0), throwsArgumentError);

      expect(() => LargestFilesAnalyzer(limit: -1), throwsArgumentError);
    });

    for (final count in [0, 3, 10, 30]) {
      test('ranks $count files in either observation order', () {
        final input = List.generate(
          count,
          (index) => observed('/$index', index),
        );

        final expected = List.generate(
          min(count, LargestFilesAnalyzer.default_limit),
          (index) => '/${count - index - 1}',
        );

        final ascending = rank(input);
        final descending = rank(input.reversed);

        expect(paths(ascending), expected);
        expect(paths(descending), expected);

        expect(ascending.is_complete, isTrue);
        expect(descending.is_complete, isTrue);
      });
    }

    test('equal logical sizes use deterministic path ordering', () {
      final input = [
        'z',
        'b',
        'd',
        'a',
        'c',
      ].map((path) => observed('/$path', 20)).toList();

      expect(paths(rank(input, limit: 3)), ['/a', '/b', '/c']);

      expect(paths(rank(input.reversed, limit: 3)), ['/a', '/b', '/c']);
    });

    test('missing logical sizes cause analytical incompleteness', () {
      final artifact = rank([
        observed('/unknown-first', null),
        observed('/known', 8),
        observed('/unknown-second', null),
      ]);

      expect(paths(artifact), ['/known']);
      expect(artifact.missing_logical_size_count, 2);
      expect(artifact.is_complete, isFalse);
    });

    test('missing allocated sizes do not affect completeness', () {
      final artifact = rank([observed('/known', 8)]);

      expect(artifact.files.single.logical_size_bytes, 8);
      expect(artifact.files.single.allocated_size_bytes, isNull);
      expect(artifact.is_complete, isTrue);
    });

    test('zero-byte regular files remain eligible', () {
      final artifact = rank([observed('/empty', 0)]);

      expect(artifact.files.length, 1);
      expect(artifact.files.single.logical_size_bytes, 0);
      expect(artifact.is_complete, isTrue);
    });

    test('excludes non-regular filesystem entries', () {
      final artifact = rank([
        for (final kind in FilesystemEntryKind.values)
          if (kind != FilesystemEntryKind.regularFile)
            observed('/${kind.name}', null, kind: kind),
        observed('/regular', 1),
      ]);

      expect(paths(artifact), ['/regular']);
      expect(artifact.missing_logical_size_count, 0);
      expect(artifact.is_complete, isTrue);
    });

    test('inspection failures belong to source coverage', () {
      final artifact = rank([inspection_failure(), observed('/regular', 1)]);

      expect(paths(artifact), ['/regular']);
      expect(artifact.missing_logical_size_count, 0);
      expect(artifact.is_complete, isTrue);
    });

    test('hard-linked paths remain independent ranking candidates', () {
      final identity = FilesystemIdentity(
        filesystem_id: 'volume',
        entry_id: 'inode',
      );

      final artifact = rank([
        observed('/b', 8, allocated: 16, identity: identity),
        observed('/a', 8, allocated: 16, identity: identity),
      ]);

      expect(paths(artifact), ['/a', '/b']);

      for (final file in artifact.files) {
        expect(file.identity, same(identity));
        expect(file.allocated_size_bytes, 16);
      }
    });

    test('ranks by logical rather than allocated size', () {
      final artifact = rank([
        observed('/logical', 100, allocated: 10),
        observed('/allocated', 20, allocated: 200),
      ]);

      expect(paths(artifact), ['/logical', '/allocated']);
    });

    test('repeated path observations resolve metadata ties consistently', () {
      final input = [
        observed('/same', 8, allocated: null),
        observed('/same', 8, allocated: 16),
        observed('/same', 8, allocated: 32),
      ];

      expect(rank(input, limit: 1).files.single.allocated_size_bytes, 32);

      expect(
        rank(input.reversed, limit: 1).files.single.allocated_size_bytes,
        32,
      );
    });

    test('independent analyzers retain independent execution state', () {
      final first = LargestFilesAnalyzer();
      final second = LargestFilesAnalyzer();

      first.analyze(observed('/first', 10));
      second.analyze(observed('/second', 20));

      expect(paths(first.finalize()), ['/first']);
      expect(paths(second.finalize()), ['/second']);
    });

    test('finalized analyzers cannot be reused', () {
      final analyzer = LargestFilesAnalyzer();

      analyzer.analyze(observed('/first', 1));
      analyzer.finalize();

      expect(() => analyzer.analyze(observed('/late', 10)), throwsStateError);

      expect(analyzer.finalize, throwsStateError);
    });

    test('finalized rankings are immutable', () {
      final artifact = rank([observed('/file', 1)]);

      expect(artifact.files.clear, throwsUnsupportedError);
    });

    test('matches independent full sorting across permutations', () {
      const fixture_count = 2000;
      const permutation_count = 6;
      const distinct_sizes = 31;
      const seed = 82;

      final random = Random(seed);

      final entries = List.generate(
        fixture_count,
        (index) => (path: '/file-$index', size: random.nextInt(distinct_sizes)),
      );

      // Establish the expected result independently of the heap.
      final sorted = [...entries]
        ..sort((first, second) {
          final size = second.size.compareTo(first.size);

          return size == 0 ? first.path.compareTo(second.path) : size;
        });

      for (final limit in [1, 10, 37]) {
        final expected = sorted.take(limit).map((entry) => entry.path).toList();

        for (var iteration = 0; iteration < permutation_count; iteration++) {
          entries.shuffle(random);

          final artifact = rank(
            entries.map((entry) => observed(entry.path, entry.size)),
            limit: limit,
          );

          expect(paths(artifact), expected);
        }
      }
    });

    test('processes large generated input with a small candidate limit', () {
      const count = 100000;
      const limit = 7;

      final artifact = rank(
        Iterable.generate(count, (index) => observed('/$index', index)),
        limit: limit,
      );

      expect(artifact.files.length, limit);

      expect(artifact.files.first.logical_size_bytes, count - 1);

      expect(artifact.files.last.logical_size_bytes, count - limit);
    });
  });
}

/// Executes largest-files analysis over synthetic [input].
///
/// [limit] supplies the maximum retained candidate count.
///
/// Returns the finalized immutable artifact.
LargestFilesArtifact rank(
  Iterable<FilesystemObservation> input, {
  int limit = LargestFilesAnalyzer.default_limit,
}) {
  final analyzer = LargestFilesAnalyzer(limit: limit);

  for (final observation in input) {
    analyzer.analyze(observation);
  }

  return analyzer.finalize();
}

/// Returns the ranked path spellings contained in [artifact].
List<String> paths(LargestFilesArtifact artifact) =>
    artifact.files.map((file) => file.path.value).toList();
