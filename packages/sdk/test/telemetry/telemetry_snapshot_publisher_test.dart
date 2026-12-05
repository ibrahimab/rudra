import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:rudra_sdk/src/telemetry/measurement/telemetry_accumulator.dart';
import 'package:rudra_sdk/src/telemetry/publication/telemetry_snapshot_publisher.dart';
import 'package:rudra_sdk/src/telemetry/sampling/telemetry_snapshot_sampler.dart';
import 'package:test/test.dart';

import 'support/telemetry_fixture.dart';

/// Checks immediate and periodic publication using controlled timer callbacks.
void main() {
  group('TelemetrySnapshotPublisher', () {
    test('publishes initial, periodic and terminal snapshots', () {
      final sampler = TelemetrySnapshotSampler(
        execution_id: 1,
        accumulator: TelemetryAccumulator(),
        monotonic_now: () => Duration.zero,
      );

      sampler.start();

      final snapshots = <ExecutionTelemetrySnapshot>[];

      late ManualTimer timer;

      final publisher = TelemetrySnapshotPublisher(
        interval: const Duration(milliseconds: 250),
        capture: sampler.capture,
        publish: snapshots.add,
        on_failure: (error, stack_trace) => fail('$error'),
        periodic_timer: (interval, callback) {
          expect(interval, const Duration(milliseconds: 250));

          timer = ManualTimer(callback);

          return timer;
        },
      );

      addTearDown(publisher.stop);

      expect(snapshots, isEmpty);

      publisher.start();

      expect(snapshots.single.status, ExecutionTelemetryStatus.active);

      timer.fire();

      expect(snapshots.length, 2);

      publisher.finish(ExecutionTelemetryStatus.completed);

      expect(snapshots.length, 3);
      expect(snapshots.last.status, ExecutionTelemetryStatus.completed);
      expect(timer.isActive, isFalse);

      timer.fire();

      expect(snapshots.length, 3);
    });

    test('sampling failure stops publication without a fabricated outcome', () {
      final sampler = TelemetrySnapshotSampler(
        execution_id: 1,
        accumulator: TelemetryAccumulator(),
        monotonic_now: () => Duration.zero,
      );

      sampler.start();

      final snapshots = <ExecutionTelemetrySnapshot>[];

      final failure = StateError('Injected sampling failure.');

      var should_fail = false;

      Object? observed_failure;

      late ManualTimer timer;

      final publisher = TelemetrySnapshotPublisher(
        interval: const Duration(milliseconds: 250),
        capture: (status) {
          if (should_fail) {
            throw failure;
          }

          return sampler.capture(status);
        },
        publish: snapshots.add,
        on_failure: (error, stack_trace) {
          observed_failure = error;
        },
        periodic_timer: (interval, callback) {
          timer = ManualTimer(callback);

          return timer;
        },
      );

      addTearDown(publisher.stop);

      publisher.start();

      should_fail = true;

      timer.fire();

      expect(observed_failure, same(failure));
      expect(timer.isActive, isFalse);
      expect(snapshots.single.is_active, isTrue);

      publisher.finish(ExecutionTelemetryStatus.failed);

      // The publisher is no longer authoritative and must not invent
      // a replacement terminal snapshot after sampling has failed.
      expect(snapshots.length, 1);
    });

    test('initial snapshot failure propagates to the execution owner', () {
      final failure = StateError('Initial sampling failed.');

      Object? observed_failure;

      final publisher = TelemetrySnapshotPublisher(
        interval: const Duration(milliseconds: 250),
        capture: (_) => throw failure,
        publish: (_) => fail('Failed capture cannot be published.'),
        on_failure: (error, stack_trace) {
          observed_failure = error;
        },
        periodic_timer: (interval, callback) {
          fail('Failed initial publication cannot start a timer.');
        },
      );

      addTearDown(publisher.stop);

      expect(publisher.start, throwsA(same(failure)));
      expect(observed_failure, same(failure));
      expect(publisher.start, throwsStateError);
    });
  });
}
