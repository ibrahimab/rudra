import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

/// Verifies budget-aware grouping independently of state and rendering.
void main() {
  group('Adaptive inspection diagnostics grouping', () {
    test('preserves exact locations whenever every record fits', () {
      final records = [
        _record('/home/Pictures/A', count: 10),
        _record('/home/Pictures/B', count: 12),
        _record('/home/Pictures'),
      ];
      final groups = _groups(records, budget: 3);

      expect(groups.map((group) => group.path.value), [
        '/home/Pictures/B',
        '/home/Pictures/A',
        '/home/Pictures',
      ]);
      expect(groups.every((group) => !group.is_aggregate), isTrue);
      expect(groups.every((group) => group.descendant_count == 0), isTrue);
      expect(groups.expand((group) => group.records), unorderedEquals(records));
    });

    test('refines dense branches while retaining sparse exact locations', () {
      final groups = _groups([
        _record('/home/repo/private-a', count: 10),
        _record('/home/repo/private-b', count: 12),
        _record('/home/repo/private-c', count: 8),
        _record('/home/downloads/archive'),
        _record('/home/documents'),
      ], budget: 3);

      expect(groups.map((group) => group.path.value), [
        '/home/repo',
        '/home/documents',
        '/home/downloads/archive',
      ]);
      expect(groups.map((group) => group.count), [30, 1, 1]);
      expect(groups.first.direct_count, 0);
      expect(groups.first.descendant_count, 30);
      expect(groups.first.records.length, 3);
    });

    test(
      'uses the available budget instead of collapsing an outlier branch',
      () {
        // Synthetic paths reproduce the observed concentration sizes, not the
        // user's filesystem names or the original diagnostic trace.
        final records = [
          for (var index = 0; index < 301; index++)
            _record('/home/Library/Containers/app-$index/private'),
          for (var index = 0; index < 136; index++)
            _record('/home/Library/Group Containers/app-$index'),
          for (var index = 0; index < 12; index++)
            _record('/home/Library/Preferences/entry-$index'),
          for (var index = 0; index < 9; index++)
            _record('/home/Library/Protected/entry-$index'),
          for (var index = 0; index < 29; index++)
            _record('/home/Library/Other-$index/private'),
          _record('/home/Pictures/A'),
          _record('/home/Pictures/B'),
          _record('/home/Desktop'),
          _record('/home/Downloads/private'),
          _record('/home/Documents/private'),
        ];
        expect(records.length, 492);

        final one = _groups(records, budget: 1);
        expect(one.single.path.value, '/home/Library');
        expect(one.single.count, 487);

        final groups = _groups(records, budget: 4);
        expect(groups.map((group) => group.path.value), [
          '/home/Library/Containers',
          '/home/Library/Group Containers',
          '/home/Library/Preferences',
          '/home/Library/Protected',
        ]);
        expect(groups.map((group) => group.count), [301, 136, 12, 9]);
        expect(groups.every((group) => group.direct_count == 0), isTrue);
        final represented = groups.expand((group) => group.records).toList();
        expect(represented.length, 458);
        expect(represented.toSet().length, represented.length);
        expect(records.length - represented.length, 34);

        final reversed = _groups(records.reversed, budget: 4);
        expect(
          reversed.map((group) => group.path.value),
          groups.map((group) => group.path.value),
        );
        expect(
          reversed.map((group) => group.count),
          groups.map((group) => group.count),
        );
      },
    );

    test('does not inflate location utility with repeated occurrences', () {
      final groups = _groups([
        _record('/home/isolated', count: 1000),
        _record('/home/shared/A'),
        _record('/home/shared/B'),
        _record('/home/shared/C'),
      ], budget: 1);

      expect(groups.single.path.value, '/home/shared');
      expect(groups.single.count, 3);
    });

    test('never derives an aggregate at the requested base', () {
      final records = [
        _record('/home', count: 5),
        for (var index = 0; index < 20; index++)
          _record('/home/branch-$index/private'),
      ];
      final groups = _groups(records, budget: 4);
      expect(groups.length, 4);
      expect(groups.first.path.value, '/home');
      expect(groups.first.count, 5);
      expect(groups.first.descendant_count, 0);
      expect(groups.every((group) => !group.is_aggregate), isTrue);
      expect(groups.expand((group) => group.records).length, 4);
    });

    test('keeps invalid and out-of-scope paths independent', () {
      final groups = _groups([
        _record('/home/valid/A'),
        _record('/home/valid/B'),
        _record('/home//invalid', count: 2),
        _record('/home-other/private', count: 3),
      ], budget: 3);
      expect(groups.map((group) => group.path.value), [
        '/home-other/private',
        '/home//invalid',
        '/home/valid',
      ]);
      expect(groups.map((group) => group.count), [3, 2, 2]);
      expect(groups.first.is_aggregate, isFalse);
      expect(groups[1].is_aggregate, isFalse);
      expect(groups.last.descendant_count, 2);
    });

    test('limits groups to the requested category and operation', () {
      final records = [
        _record('/home/shared/A'),
        _record('/home/shared/B'),
        _record('/home/shared/C', operation: TargetInspectionOperation.inspect),
        _record('/home/shared/D', code: TargetInspectionErrorCode.notFound),
      ];
      final groups = _groups(
        records,
        budget: 1,
        code: TargetInspectionErrorCode.permissionDenied,
        operation: TargetInspectionOperation.openTraversalDirectory,
      );
      expect(groups.single.path.value, '/home/shared');
      expect(groups.single.count, 2);
      expect(groups.single.records, unorderedEquals(records.take(2)));
    });

    test('accepts zero budget and rejects negative budgets', () {
      final records = [_record('/home/private')];
      expect(_groups(records, budget: 0), isEmpty);
      expect(() => _groups(records, budget: -1), throwsArgumentError);
      expect(_groups(const [], budget: 4), isEmpty);
    });
  });
}

/// Creates a diagnostic record for [path] with configurable count and identity.
InspectionDiagnostic _record(
  String path, {
  int count = 1,
  TargetInspectionErrorCode code = TargetInspectionErrorCode.permissionDenied,
  TargetInspectionOperation operation =
      TargetInspectionOperation.openTraversalDirectory,
}) => InspectionDiagnostic(
  issue: InspectionIssue(
    code: code,
    operation: operation,
    path: TargetPath(path),
    message: 'Inspection failed.',
  ),
  count: count,
);

/// Selects groups from a validated fixture snapshot with a path-row [budget].
List<InspectionDiagnosticGroup> _groups(
  Iterable<InspectionDiagnostic> records, {
  required int budget,
  TargetInspectionErrorCode? code,
  TargetInspectionOperation? operation,
}) => const InspectionDiagnosticsGrouping().group(
  InspectionDiagnosticsSnapshot(
    execution_id: 1,
    base: TargetPath('/home'),
    is_final: false,
    records: records,
  ),
  path_semantics: const PosixTargetPathSemantics(),
  max_groups: budget,
  code: code,
  operation: operation,
);
