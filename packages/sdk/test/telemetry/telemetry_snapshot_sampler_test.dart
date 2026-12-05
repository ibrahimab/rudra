import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:rudra_sdk/src/telemetry/measurement/telemetry_accumulator.dart';
import 'package:rudra_sdk/src/telemetry/sampling/telemetry_snapshot_sampler.dart';
import 'package:test/test.dart';

import 'support/telemetry_fixture.dart';

/// Checks cumulative and interval measurements using an injected monotonic
/// clock.
void main() {
  group('TelemetrySnapshotSampler', () {
    test('derives interval measurements independently of publication', () {
      var now = const Duration(seconds: 10);

      final accumulator = TelemetryAccumulator();

      final sampler = TelemetrySnapshotSampler(
        execution_id: 1,
        accumulator: accumulator,
        monotonic_now: () => now,
      );

      sampler.start();

      accumulator.consume(observed('/first', size: 10));
      accumulator.consume(observed('/second', size: 20));

      now += const Duration(milliseconds: 250);

      final first = sampler.capture(ExecutionTelemetryStatus.active);

      expect(first.elapsed, const Duration(milliseconds: 250));
      expect(first.sample_observations, 2);
      expect(first.observations_per_second, 8);
      expect(first.logical_bytes, 30);

      now += const Duration(milliseconds: 750);

      final second = sampler.capture(ExecutionTelemetryStatus.active);

      expect(second.elapsed, const Duration(seconds: 1));
      expect(second.sample_elapsed, const Duration(milliseconds: 750));
      expect(second.sample_observations, 0);
      expect(second.observations_per_second, 0);
      expect(second.average_observations_per_second, 2);
    });

    test('requires initialized monotonic timing', () {
      final sampler = TelemetrySnapshotSampler(
        execution_id: 1,
        accumulator: TelemetryAccumulator(),
      );

      expect(
        () => sampler.capture(ExecutionTelemetryStatus.active),
        throwsStateError,
      );

      sampler.start();

      expect(sampler.start, throwsStateError);
    });

    test('rejects clock regression without changing the prior baseline', () {
      var now = Duration.zero;

      final accumulator = TelemetryAccumulator();

      final sampler = TelemetrySnapshotSampler(
        execution_id: 1,
        accumulator: accumulator,
        monotonic_now: () => now,
      );

      sampler.start();

      now = const Duration(seconds: 2);

      sampler.capture(ExecutionTelemetryStatus.active);

      now = const Duration(seconds: 1);

      expect(
        () => sampler.capture(ExecutionTelemetryStatus.active),
        throwsStateError,
      );

      now = const Duration(seconds: 3);

      accumulator.consume(observed('/file', size: 1));

      final snapshot = sampler.capture(ExecutionTelemetryStatus.completed);

      expect(snapshot.elapsed, const Duration(seconds: 3));
      expect(snapshot.sample_elapsed, const Duration(seconds: 1));
      expect(snapshot.sample_observations, 1);
    });
  });
}
