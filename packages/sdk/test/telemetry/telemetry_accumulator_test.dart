import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:rudra_sdk/src/telemetry/measurement/telemetry_accumulator.dart';
import 'package:test/test.dart';

import 'support/telemetry_fixture.dart';

/// Checks entry classification, unknown sizes and observations with inspection
/// issues.
void main() {
  group('TelemetryAccumulator', () {
    test('classifies observations without timing or publication', () {
      final accumulator = TelemetryAccumulator();

      accumulator.consume(observed('/known', size: 1024));
      accumulator.consume(observed('/empty', size: 0));
      accumulator.consume(observed('/unknown'));

      accumulator.consume(
        observed('/directory', kind: FilesystemEntryKind.directory, size: 4096),
      );

      accumulator.consume(
        observed('/link', kind: FilesystemEntryKind.symbolicLink, size: 256),
      );

      accumulator.consume(inspection_failure('/inaccessible'));

      final measurements = accumulator.capture();

      expect(measurements.regular_files, 3);
      expect(measurements.directories, 1);
      expect(measurements.other_entries, 1);
      expect(measurements.inspection_issues, 1);
      expect(measurements.total_observations, 6);
      expect(measurements.logical_bytes, 1024);
      expect(measurements.missing_logical_sizes, 1);
      expect(measurements.latest_path!.value, '/inaccessible');
    });

    test('captured measurements remain immutable', () {
      final accumulator = TelemetryAccumulator();

      accumulator.consume(observed('/first', size: 10));

      final first = accumulator.capture();

      accumulator.consume(observed('/second', size: 20));

      final second = accumulator.capture();

      expect(first.regular_files, 1);
      expect(first.logical_bytes, 10);
      expect(first.latest_path!.value, '/first');

      expect(second.regular_files, 2);
      expect(second.logical_bytes, 30);
      expect(second.latest_path!.value, '/second');
    });

    test('logical byte overflow rejects the observation atomically', () {
      const maximum_int = 0x7fffffffffffffff;

      final accumulator = TelemetryAccumulator();

      accumulator.consume(observed('/largest', size: maximum_int));

      expect(
        () => accumulator.consume(observed('/overflow', size: 1)),
        throwsRangeError,
      );

      final measurements = accumulator.capture();

      expect(measurements.logical_bytes, maximum_int);
      expect(measurements.regular_files, 1);
      expect(measurements.latest_path!.value, '/largest');
    });
  });
}
