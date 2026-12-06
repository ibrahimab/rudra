import 'dart:convert';

import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:rudra_sdk/src/diagnostics/inspection_diagnostics_accumulator.dart';
import 'package:test/test.dart';

import '../telemetry/support/telemetry_fixture.dart';

/// Verifies retained diagnostics independently of telemetry measurement.
void main() {
  group('Diagnostic accumulation', () {
    test('retains every distinct path and counts repeated failures', () {
      final accumulator = InspectionDiagnosticsAccumulator();
      for (var index = 0; index < 100; index++) {
        accumulator.consume(_failure('/home/private/$index'));
      }
      final first = accumulator.capture();
      accumulator.consume(
        _failure('/home/private/0', message: 'Later failure.'),
      );
      expect(accumulator.consume(observed('/home/file', size: 1024)), isFalse);
      final records = accumulator.capture();
      expect(accumulator.count, 101);
      expect(records.length, 100);
      expect(records.first.count, 2);
      expect(records.first.issue.message, 'Permission denied.');
      expect(first.first.count, 1);
      expect(records.last.issue.path.value, '/home/private/99');
      expect(() => first.clear(), throwsUnsupportedError);
    });

    test('distinguishes categories and operations at the same path', () {
      final accumulator = InspectionDiagnosticsAccumulator();
      accumulator.consume(_failure('/home/private'));
      accumulator.consume(
        _failure('/home/private', operation: TargetInspectionOperation.inspect),
      );
      accumulator.consume(
        _failure('/home/private', code: TargetInspectionErrorCode.notFound),
      );
      expect(accumulator.capture().length, 3);
      expect(accumulator.count, 3);
    });
  });

  group('Diagnostic grouping', () {
    test('finds common ancestors and preserves exact group totals', () {
      final groups = _groups([
        _record('/home/Pictures/Photo Booth/A', count: 10),
        _record('/home/Pictures/Photo Booth/B', count: 10),
        _record('/home/Downloads/private', count: 7),
        _record('/home/Downloads/archive', count: 5),
      ], max_groups: 2);
      expect(groups.map((group) => group.path.value), [
        '/home/Pictures/Photo Booth',
        '/home/Downloads',
      ]);
      expect(groups.map((group) => group.count), [20, 12]);
      expect(groups.every((group) => group.is_aggregate), isTrue);
      expect(groups.expand((group) => group.records).length, 4);
    });

    test('does not group unrelated paths by textual prefix', () {
      final groups = _groups([
        _record('/home/Pictures/private', count: 3),
        _record('/home/PicturesBackup/private', count: 4),
        _record('/home-other/private', count: 2),
        _record('/home', count: 1),
      ]);
      expect(groups.map((group) => group.path.value), [
        '/home/PicturesBackup/private',
        '/home/Pictures/private',
        '/home-other/private',
        '/home',
      ]);
      expect(groups.every((group) => !group.is_aggregate), isTrue);
    });

    test(
      'keeps categories and operations separate and orders ties by path',
      () {
        final records = [
          _record('/home/Z'),
          _record('/home/A'),
          _record('/home/A/B', operation: TargetInspectionOperation.inspect),
          _record('/home/A/C', code: TargetInspectionErrorCode.notFound),
        ];
        final groups = _groups(records);
        expect(groups.length, 4);
        expect(groups.every((group) => group.count == 1), isTrue);
        expect(
          _groups(records.reversed).map((group) => group.path.value),
          groups.map((group) => group.path.value),
        );
        final denials = groups.where(
          (group) =>
              group.code == TargetInspectionErrorCode.permissionDenied &&
              group.operation ==
                  TargetInspectionOperation.openTraversalDirectory,
        );
        expect(denials.map((group) => group.path.value), [
          '/home/A',
          '/home/Z',
        ]);
      },
    );

    test('retains both an affected ancestor and its descendant records', () {
      final group = _groups([
        _record('/home/Pictures', count: 2),
        _record('/home/Pictures/private', count: 3),
      ], max_groups: 1).single;
      expect(group.path.value, '/home/Pictures');
      expect(group.count, 5);
      expect(group.direct_count, 2);
      expect(group.descendant_count, 3);
      expect(group.records.length, 2);
      expect(group.is_aggregate, isTrue);
    });
  });

  group('Diagnostic validation and serialization', () {
    test('rejects invalid counts, identities and overflow', () {
      expect(() => _record('/home/private', count: 0), throwsArgumentError);
      expect(() => _snapshot(const [], execution_id: 0), throwsArgumentError);
      expect(
        () => _snapshot([_record('/home/private'), _record('/home/private')]),
        _throws_issue('diagnostics.duplicate_record'),
      );
      expect(
        () => _snapshot([
          _record('/home/A', count: 0x7fffffffffffffff),
          _record('/home/B'),
        ]),
        _throws_issue('diagnostics.count_overflow'),
      );
    });

    test('snapshots defensively copy records', () {
      final records = [_record('/home/private')];
      final snapshot = _snapshot(records);
      records.clear();
      expect(snapshot.count, 1);
      expect(() => snapshot.records.clear(), throwsUnsupportedError);
    });

    test(
      'round trips empty and finalized state with exact diagnostic facts',
      () {
        const codec = InspectionDiagnosticsStateCodec();
        const empty = InspectionDiagnosticsState(execution: null);
        expect(codec.decode(codec.encode(empty)).execution, isNull);
        final state = InspectionDiagnosticsState(
          execution: _snapshot([
            _record('/home/Pictures/A', count: 20),
            _record('/home/Downloads/A', count: 12),
          ], is_final: true),
        );
        final payload = codec.encode(state);
        final restored = codec.decode(jsonDecode(jsonEncode(payload)));
        expect(codec.encode(restored), payload);
        expect(restored.execution!.count, 32);
        expect(restored.execution!.is_final, isTrue);
        expect(
          restored.execution!.records.first.issue.message,
          'Permission denied.',
        );
      },
    );

    test('rejects malformed or duplicate wire records', () {
      const codec = InspectionDiagnosticsStateCodec();
      final encoded = codec.encode(
        InspectionDiagnosticsState(
          execution: _snapshot([_record('/home/private')]),
        ),
      );
      final payload = encoded['execution']! as Map<String, Object?>;
      final record =
          (payload['records']! as List).single as Map<String, Object?>;
      final malformed = [
        <String, Object?>{...payload}..remove('records'),
        {...payload, 'execution_id': 0},
        {...payload, 'is_final': 'true'},
        {...payload, 'records': null},
        {
          ...payload,
          'records': [
            {...record, 'count': 0},
          ],
        },
        {
          ...payload,
          'records': [record, record],
        },
        {...payload, 'unexpected': true},
      ];
      for (final invalid in malformed) {
        expect(
          () => codec.decode({'execution': invalid}),
          throwsFormatException,
        );
      }
    });
  });

  group('Diagnostic source and composition', () {
    test('publishes only changed measurements and immediately finalizes', () {
      late ManualTimer timer;
      final source = InspectionDiagnosticsSource(
        base: TargetPath('/home'),
        periodic_timer: (_, callback) => timer = ManualTimer(callback),
      );
      addTearDown(source.close);
      source.begin(execution_id: 1);
      final initial = source.current;
      source.consume(observed('/home/file', size: 1024));
      timer.fire();
      expect(source.current, same(initial));
      source.consume(_failure('/home/private'));
      expect(source.current, same(initial));
      timer.fire();
      final changed = source.current;
      expect(changed.execution!.count, 1);
      timer.fire();
      expect(source.current, same(changed));
      source.consume(_failure('/home/another'));
      source.finish();
      expect(source.current.execution!.count, 2);
      expect(source.current.execution!.is_final, isTrue);
      expect(timer.isActive, isFalse);
      expect(() => source.consume(_failure('/home/late')), throwsStateError);
    });

    test('coalesces a paused subscription to finalized diagnostics', () async {
      final source = InspectionDiagnosticsSource(base: TargetPath('/home'));
      final received = <InspectionDiagnosticsState>[];
      final subscription = source.observe().listen(received.add);
      addTearDown(() async {
        await subscription.cancel();
        await source.close();
      });
      await settle_observation();
      expect(received.single.execution, isNull);
      subscription.pause();
      source.begin(execution_id: 1);
      for (var index = 0; index < 100; index++) {
        source.consume(_failure('/home/private/$index'));
      }
      source.finish();
      subscription.resume();
      await settle_observation();
      expect(received.length, 2);
      expect(received.last.execution!.count, 100);
      expect(received.last.execution!.is_final, isTrue);
    });

    test(
      'retains unchanged slices and round trips final composite state',
      () async {
        final telemetry = TelemetryFixture();
        late ManualTimer timer;
        final diagnostics = InspectionDiagnosticsSource(
          base: TargetPath('/home'),
          periodic_timer: (_, callback) => timer = ManualTimer(callback),
        );
        final telemetry_codec = const TelemetryStateCodec().slice_codec;
        final diagnostic_codec =
            const InspectionDiagnosticsStateCodec().slice_codec;
        final telemetry_source = StateSliceSource(
          codec: telemetry_codec,
          observe: telemetry.source.observe,
        );
        final diagnostic_source = StateSliceSource(
          codec: diagnostic_codec,
          observe: diagnostics.observe,
        );
        final states = coordinate_state<RudraState>((inputs) {
          final retain_telemetry = telemetry_source.retain(inputs);
          final retain_diagnostics = diagnostic_source.retain(inputs);
          return () => RudraState(
            required_slices: [
              TelemetryState.key,
              InspectionDiagnosticsState.key,
            ],
            slices: [retain_telemetry(), retain_diagnostics()],
          );
        });
        final received = <RudraState>[];
        final subscription = states.listen(received.add);
        addTearDown(() async {
          await subscription.cancel();
          await diagnostics.close();
          await telemetry.close();
        });
        await settle_observation();
        final execution = telemetry.source.begin();
        diagnostics.begin(execution_id: execution.execution_id);
        await settle_observation();
        final initial_diagnostics = received.last.inspection_diagnostics;
        final success = observed('/home/file', size: 1024);
        execution.consume(success);
        diagnostics.consume(success);
        telemetry.advance(const Duration(seconds: 1));
        await settle_observation();
        expect(received.last.inspection_diagnostics, same(initial_diagnostics));
        final retained_telemetry = received.last.telemetry;
        final failure = _failure('/home/private');
        execution.consume(failure);
        diagnostics.consume(failure);
        timer.fire();
        await settle_observation();
        expect(received.last.telemetry, same(retained_telemetry));
        expect(received.last.inspection_diagnostics.execution!.count, 1);
        diagnostics.finish();
        execution.finish(ExecutionTelemetryStatus.completed);
        await settle_observation();
        final state = received.last;
        expect(
          state.telemetry.execution!.inspection_issues,
          state.inspection_diagnostics.execution!.count,
        );
        expect(state.inspection_diagnostics.execution!.is_final, isTrue);
        final codec = RudraStateCodec(
          codecs: [telemetry_codec, diagnostic_codec],
        );
        final encoded = codec.encode(state);
        expect(
          codec.encode(codec.decode(jsonDecode(jsonEncode(encoded)))),
          encoded,
        );
      },
    );
  });
}

/// Creates a configurable failed observation for diagnostic fixtures.
FilesystemObservation _failure(
  String path, {
  TargetInspectionErrorCode code = TargetInspectionErrorCode.permissionDenied,
  TargetInspectionOperation operation =
      TargetInspectionOperation.openTraversalDirectory,
  String message = 'Permission denied.',
}) => FilesystemObservation.failure(
  InspectionIssue(
    code: code,
    operation: operation,
    path: TargetPath(path),
    message: message,
  ),
);

/// Creates a retained aggregate for one affected path.
InspectionDiagnostic _record(
  String path, {
  int count = 1,
  TargetInspectionErrorCode code = TargetInspectionErrorCode.permissionDenied,
  TargetInspectionOperation operation =
      TargetInspectionOperation.openTraversalDirectory,
}) => InspectionDiagnostic(
  issue: _failure(path, code: code, operation: operation).issue!,
  count: count,
);

/// Creates a diagnostic snapshot for the fixture's execution and scope.
InspectionDiagnosticsSnapshot _snapshot(
  Iterable<InspectionDiagnostic> records, {
  int execution_id = 1,
  bool is_final = false,
}) => InspectionDiagnosticsSnapshot(
  execution_id: execution_id,
  base: TargetPath('/home'),
  is_final: is_final,
  records: records,
);

/// Groups records using the fixture's target-native path semantics.
List<InspectionDiagnosticGroup> _groups(
  Iterable<InspectionDiagnostic> records, {
  int? max_groups,
}) => const InspectionDiagnosticsGrouping().group(
  _snapshot(records),
  path_semantics: const PosixTargetPathSemantics(),
  max_groups: max_groups ?? records.length,
);

/// Matches a structured validation exception containing [code].
Matcher _throws_issue(String code) => throwsA(
  isA<ValidationException>().having(
    (error) => error.issues.map((issue) => issue.code),
    'issue codes',
    contains(code),
  ),
);
