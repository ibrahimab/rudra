import 'dart:convert';

import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

import 'support/telemetry_fixture.dart';

/// Verifies bounded inspection diagnostics, snapshot immutability,
/// aggregate validation and strict serialization.
void main() {
  group('Inspection diagnostic measurements', () {
    test('retains first distinct paths while counting every failure', () {
      final fixture = TelemetryFixture();

      addTearDown(fixture.close);

      final execution = fixture.source.begin();

      const operation = TargetInspectionOperation.openTraversalDirectory;

      execution.consume(_failure('/private/first', operation: operation));
      execution.consume(_failure('/private/first', operation: operation));
      execution.consume(_failure('/private/second', operation: operation));
      execution.consume(_failure('/private/third', operation: operation));
      execution.consume(_failure('/private/fourth', operation: operation));

      fixture.advance(const Duration(seconds: 1));

      final snapshot = fixture.source.current.execution!;
      final group = snapshot.inspection_issue_groups.single;

      expect(snapshot.inspection_issues, 5);
      expect(group.count, 5);
      expect(group.operation, operation);

      expect(group.samples.map((sample) => sample.path.value), [
        '/private/first',
        '/private/second',
        '/private/third',
      ]);
    });

    test('retains independent error categories and operations', () {
      final fixture = TelemetryFixture();

      addTearDown(fixture.close);

      final execution = fixture.source.begin();

      execution.consume(
        _failure(
          '/private',
          operation: TargetInspectionOperation.openTraversalDirectory,
        ),
      );

      execution.consume(_failure('/private/file'));

      execution.consume(
        _failure('/missing', code: TargetInspectionErrorCode.notFound),
      );

      fixture.advance(const Duration(seconds: 1));

      final snapshot = fixture.source.current.execution!;

      expect(snapshot.inspection_issues, 3);
      expect(snapshot.inspection_issue_groups.length, 3);

      expect(
        snapshot.inspection_issue_groups.map(
          (group) => (group.code, group.operation),
        ),
        [
          (
            TargetInspectionErrorCode.permissionDenied,
            TargetInspectionOperation.openTraversalDirectory,
          ),
          (
            TargetInspectionErrorCode.permissionDenied,
            TargetInspectionOperation.inspect,
          ),
          (
            TargetInspectionErrorCode.notFound,
            TargetInspectionOperation.inspect,
          ),
        ],
      );
    });

    test('successful observations preserve retained diagnostics', () {
      final fixture = TelemetryFixture();

      addTearDown(fixture.close);

      final execution = fixture.source.begin();

      execution.consume(_failure('/private'));

      fixture.advance(const Duration(seconds: 1));

      final first = fixture.source.current.execution!;

      execution.consume(observed('/accessible', size: 1024));
      execution.consume(_failure('/another-private'));

      fixture.advance(const Duration(seconds: 1));

      final second = fixture.source.current.execution!;

      expect(first.inspection_issues, 1);
      expect(first.inspection_issue_groups.single.samples.length, 1);

      expect(second.inspection_issues, 2);
      expect(second.inspection_issue_groups.single.samples.length, 2);

      expect(
        second.inspection_issue_groups.single.samples.first.path.value,
        '/private',
      );

      execution.consume(observed('/latest', size: 2048));
      execution.finish(ExecutionTelemetryStatus.completed);

      final terminal = fixture.source.current.execution!;

      expect(terminal.latest_path!.value, '/latest');
      expect(terminal.inspection_issues, 2);
      expect(terminal.inspection_issue_groups.single.count, 2);

      expect(
        terminal.inspection_issue_groups.single.samples.first.path.value,
        '/private',
      );
    });

    test('captured diagnostic collections are immutable', () {
      final fixture = TelemetryFixture();

      addTearDown(fixture.close);

      final execution = fixture.source.begin();

      execution.consume(_failure('/private'));

      fixture.advance(const Duration(seconds: 1));

      final groups = fixture.source.current.execution!.inspection_issue_groups;

      expect(() => groups.clear(), throwsUnsupportedError);

      expect(() => groups.single.samples.clear(), throwsUnsupportedError);
    });
  });

  group('Inspection diagnostic validation', () {
    test('rejects positive issue totals without diagnostic groups', () {
      expect(
        () => _snapshot(1, const []),
        _throws_issue('telemetry.inspection_issue_total_mismatch'),
      );
    });

    test('rejects inconsistent aggregate counts', () {
      final group = _group(count: 2);

      expect(
        () => _snapshot(1, [group]),
        _throws_issue('telemetry.inspection_issue_total_mismatch'),
      );
    });

    test('rejects duplicate category and operation identities', () {
      final group = _group();

      expect(
        () => _snapshot(2, [group, group]),
        _throws_issue('telemetry.duplicate_inspection_issue_group'),
      );
    });

    test('rejects nonpositive group counts', () {
      expect(
        () => _snapshot(1, [_group(count: 0)]),
        _throws_issue('telemetry.invalid_inspection_issue_group_count'),
      );
    });

    test('rejects groups without representative samples', () {
      expect(
        () => _snapshot(1, [_group(samples: const [])]),
        _throws_issue('telemetry.invalid_inspection_issue_sample_count'),
      );
    });

    test('rejects samples exceeding the group count', () {
      final samples = [_failure('/first').issue!, _failure('/second').issue!];

      expect(
        () => _snapshot(1, [_group(samples: samples)]),
        _throws_issue('telemetry.inspection_issue_samples_exceed_count'),
      );
    });

    test('rejects samples exceeding the retention limit', () {
      final samples = List.generate(
        TelemetryInspectionIssueGroup.sample_limit + 1,
        (index) => _failure('/private/$index').issue!,
      );

      expect(
        () => _snapshot(samples.length, [
          _group(count: samples.length, samples: samples),
        ]),
        _throws_issue('telemetry.invalid_inspection_issue_sample_count'),
      );
    });

    test('rejects samples belonging to another category', () {
      final sample = _failure(
        '/missing',
        code: TargetInspectionErrorCode.notFound,
      ).issue!;

      expect(
        () => _snapshot(1, [
          _group(samples: [sample]),
        ]),
        _throws_issue('telemetry.inspection_issue_sample_mismatch'),
      );
    });

    test('rejects samples belonging to another operation', () {
      final sample = _failure(
        '/private',
        operation: TargetInspectionOperation.openTraversalDirectory,
      ).issue!;

      expect(
        () => _snapshot(1, [
          _group(samples: [sample]),
        ]),
        _throws_issue('telemetry.inspection_issue_sample_mismatch'),
      );
    });

    test('rejects duplicate representative paths', () {
      final sample = _failure('/private').issue!;

      expect(
        () => _snapshot(2, [
          _group(count: 2, samples: [sample, sample]),
        ]),
        _throws_issue('telemetry.duplicate_inspection_issue_sample_path'),
      );
    });
  });

  group('Inspection diagnostic serialization', () {
    test('round trips diagnostic facts through JSON serialization', () {
      final fixture = TelemetryFixture();

      addTearDown(fixture.close);

      final execution = fixture.source.begin();

      execution.consume(
        _failure(
          '/private',
          operation: TargetInspectionOperation.openTraversalDirectory,
        ),
      );

      execution.consume(
        _failure('/missing', code: TargetInspectionErrorCode.notFound),
      );

      execution.finish(ExecutionTelemetryStatus.completed);

      const codec = TelemetryStateCodec();

      final encoded = codec.encode(fixture.source.current);

      final restored = codec.decode(jsonDecode(jsonEncode(encoded)));

      expect(codec.encode(restored), encoded);

      final snapshot = restored.execution!;

      expect(snapshot.inspection_issues, 2);
      expect(snapshot.inspection_issue_groups.length, 2);

      final denial = snapshot.inspection_issue_groups.first;

      expect(denial.code, TargetInspectionErrorCode.permissionDenied);
      expect(
        denial.operation,
        TargetInspectionOperation.openTraversalDirectory,
      );

      expect(denial.count, 1);
      expect(denial.samples.single.path.value, '/private');
      expect(denial.samples.single.message, 'Injected inspection failure.');
    });

    test('rejects malformed or inconsistent diagnostic payloads', () {
      const codec = TelemetryStateCodec();

      final encoded = codec.encode(
        TelemetryState(execution: _snapshot(1, [_group()])),
      );

      final payload = Map<String, Object?>.of(
        encoded['execution']! as Map<String, Object?>,
      );

      final group =
          (payload['inspection_issue_groups']! as List<Object?>).single
              as Map<String, Object?>;

      final invalid_payloads = [
        <String, Object?>{...payload}..remove('inspection_issue_groups'),
        {...payload, 'inspection_issue_groups': null},
        {...payload, 'inspection_issue_groups': []},
        {
          ...payload,
          'inspection_issue_groups': [
            {...group, 'code': 'unknown'},
          ],
        },
        {
          ...payload,
          'inspection_issue_groups': [
            {...group, 'operation': 'unknown'},
          ],
        },
        {
          ...payload,
          'inspection_issue_groups': [
            {...group, 'count': 2},
          ],
        },
        {
          ...payload,
          'inspection_issue_groups': [
            {...group, 'samples': []},
          ],
        },
        {
          ...payload,
          'inspection_issue_groups': [group, group],
        },
        {
          ...payload,
          'inspection_issue_groups': [
            {...group, 'unexpected': true},
          ],
        },
      ];

      for (final invalid in invalid_payloads) {
        expect(
          () => codec.decode({'execution': invalid}),
          throwsFormatException,
          reason: invalid.toString(),
        );
      }
    });
  });
}

/// Creates a failed observation with independently configurable
/// category, operation and affected path.
FilesystemObservation _failure(
  String path, {
  TargetInspectionErrorCode code = TargetInspectionErrorCode.permissionDenied,
  TargetInspectionOperation operation = TargetInspectionOperation.inspect,
}) {
  return FilesystemObservation.failure(
    InspectionIssue(
      code: code,
      operation: operation,
      path: TargetPath(path),
      message: 'Injected inspection failure.',
    ),
  );
}

/// Constructs a candidate group for independent validation tests.
TelemetryInspectionIssueGroup _group({
  int count = 1,
  List<InspectionIssue>? samples,
}) {
  return TelemetryInspectionIssueGroup(
    code: TargetInspectionErrorCode.permissionDenied,
    operation: TargetInspectionOperation.inspect,
    count: count,
    samples: samples ?? [_failure('/private').issue!],
  );
}

/// Constructs a candidate execution snapshot containing only
/// inspection issue observations.
ExecutionTelemetrySnapshot _snapshot(
  int count,
  List<TelemetryInspectionIssueGroup> groups,
) {
  return ExecutionTelemetrySnapshot(
    execution_id: 1,
    status: ExecutionTelemetryStatus.active,
    regular_files: 0,
    directories: 0,
    other_entries: 0,
    inspection_issues: count,
    inspection_issue_groups: groups,
    logical_bytes: 0,
    missing_logical_sizes: 0,
    elapsed: Duration.zero,
    sample_elapsed: Duration.zero,
    sample_observations: 0,
    latest_path: count == 0 ? null : TargetPath('/private'),
  );
}

/// Matches a structured validation exception containing [code].
Matcher _throws_issue(String code) {
  return throwsA(
    isA<ValidationException>().having(
      (error) => error.issues.map((issue) => issue.code),
      'validation issue codes',
      contains(code),
    ),
  );
}
