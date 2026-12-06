import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

/// Exercises individual and independently reportable snapshot invariants.
void main() {
  group('Telemetry snapshot validation', () {
    test('aggregates independent invalid measurements', () {
      expect(
        () => _snapshot(
          execution_id: 0,
          regular_files: -1,
          logical_bytes: -1,
          elapsed: const Duration(seconds: -1),
          sample_observations: -1,
        ),
        _throws_issues([
          'telemetry.invalid_execution_id',
          'telemetry.negative_counter',
          'telemetry.negative_logical_bytes',
          'telemetry.negative_elapsed',
          'telemetry.negative_sample_count',
        ]),
      );
    });

    test('reports each negative observation counter independently', () {
      expect(
        () => _snapshot(
          regular_files: -1,
          directories: -1,
          other_entries: -1,
          inspection_issues: -1,
        ),
        throwsA(
          isA<ValidationException>().having(
            (error) => error.issues.map((issue) => issue.field),
            'affected fields',
            [
              'regular_files',
              'directories',
              'other_entries',
              'inspection_issues',
            ],
          ),
        ),
      );
    });

    test('rejects missing sizes exceeding regular-file measurements', () {
      expect(
        () => _snapshot(missing_logical_sizes: 1),
        _throws_issues(['telemetry.missing_sizes_exceed_files']),
      );
    });

    test('rejects negative missing-size measurements', () {
      expect(
        () => _snapshot(missing_logical_sizes: -1),
        _throws_issues(['telemetry.negative_missing_sizes']),
      );
    });

    test('rejects logical bytes without known regular-file sizes', () {
      expect(
        () => _snapshot(logical_bytes: 1024),
        _throws_issues(['telemetry.logical_bytes_without_known_sizes']),
      );
    });

    test('rejects a sample duration exceeding execution duration', () {
      expect(
        () => _snapshot(
          elapsed: const Duration(seconds: 1),
          sample_elapsed: const Duration(seconds: 2),
        ),
        _throws_issues(['telemetry.sample_exceeds_elapsed']),
      );
    });

    test('rejects a negative sample duration', () {
      expect(
        () => _snapshot(sample_elapsed: const Duration(microseconds: -1)),
        _throws_issues(['telemetry.negative_sample_elapsed']),
      );
    });

    test('rejects a sample count exceeding total observations', () {
      expect(
        () => _snapshot(sample_observations: 1),
        _throws_issues(['telemetry.sample_exceeds_observations']),
      );
    });

    test('rejects a retained path without consumed observations', () {
      expect(
        () => _snapshot(latest_path: TargetPath('/workspace/file')),
        _throws_issues(['telemetry.path_without_observations']),
      );
    });

    test('requires a path after consuming an observation', () {
      expect(
        () => _snapshot(inspection_issues: 1),
        _throws_issues(['telemetry.missing_latest_path']),
      );
    });

    test('rejects native integer overflow in the derived entry count', () {
      const maximum_int = 0x7fffffffffffffff;

      expect(
        () => _snapshot(regular_files: maximum_int, directories: 1),
        _throws_issues(['telemetry.entry_count_overflow']),
      );
    });

    test('rejects native integer overflow in the total observation count', () {
      const maximum_int = 0x7fffffffffffffff;

      expect(
        () => _snapshot(regular_files: maximum_int, inspection_issues: 1),
        _throws_issues(['telemetry.observation_count_overflow']),
      );
    });

    test('accepts established empty measurements', () {
      final snapshot = _snapshot();

      expect(snapshot.total_observations, 0);
      expect(snapshot.latest_path, isNull);
    });

    test('accepts an observed zero-byte regular file', () {
      final snapshot = _snapshot(
        regular_files: 1,
        latest_path: TargetPath('/workspace/empty'),
      );

      expect(snapshot.logical_bytes, 0);
      expect(snapshot.known_logical_sizes, 1);
    });
  });
}

/// Matches exactly the expected validation issue [codes].
///
/// Checking the complete collection also detects misleading secondary
/// diagnostics produced by dependent validation rules.
Matcher _throws_issues(List<String> codes) {
  return throwsA(
    isA<ValidationException>().having(
      (error) => error.issues.map((issue) => issue.code),
      'validation issue codes',
      codes,
    ),
  );
}

/// Constructs a candidate snapshot using independently configurable values.
///
/// Defaults represent valid established empty measurements. Individual
/// tests replace selected values to exercise specific invariants.
ExecutionTelemetrySnapshot _snapshot({
  int execution_id = 1,
  int regular_files = 0,
  int directories = 0,
  int other_entries = 0,
  int inspection_issues = 0,
  int logical_bytes = 0,
  int missing_logical_sizes = 0,
  Duration elapsed = Duration.zero,
  Duration sample_elapsed = Duration.zero,
  int sample_observations = 0,
  TargetPath? latest_path,
}) {
  return ExecutionTelemetrySnapshot(
    execution_id: execution_id,
    status: ExecutionTelemetryStatus.active,
    regular_files: regular_files,
    directories: directories,
    other_entries: other_entries,
    inspection_issues: inspection_issues,
    inspection_issue_groups: [
      if (inspection_issues > 0)
        TelemetryInspectionIssueGroup(
          code: TargetInspectionErrorCode.permissionDenied,
          operation: TargetInspectionOperation.inspect,
          count: inspection_issues,
          samples: [
            InspectionIssue(
              code: TargetInspectionErrorCode.permissionDenied,
              operation: TargetInspectionOperation.inspect,
              path: TargetPath('/workspace/private'),
              message: 'Injected inspection failure.',
            ),
          ],
        ),
    ],
    logical_bytes: logical_bytes,
    missing_logical_sizes: missing_logical_sizes,
    elapsed: elapsed,
    sample_elapsed: sample_elapsed,
    sample_observations: sample_observations,
    latest_path: latest_path,
  );
}
