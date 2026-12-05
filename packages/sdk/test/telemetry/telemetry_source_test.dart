import 'dart:async';

import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

import 'support/telemetry_fixture.dart';

/// Checks authoritative observation, execution retention, failures and explicit
/// retirement.
void main() {
  group('Execution telemetry measurements', () {
    test('classifies observations and accounts for logical sizes', () async {
      final fixture = TelemetryFixture();

      addTearDown(fixture.close);

      final execution = fixture.source.begin();

      execution.consume(observed('/workspace/known', size: 1024));
      execution.consume(observed('/workspace/empty', size: 0));
      execution.consume(observed('/workspace/unknown'));

      execution.consume(
        observed(
          '/workspace/directory',
          kind: FilesystemEntryKind.directory,
          size: 4096,
        ),
      );

      execution.consume(
        observed(
          '/workspace/link',
          kind: FilesystemEntryKind.symbolicLink,
          size: 128,
        ),
      );

      execution.consume(inspection_failure('/workspace/inaccessible'));

      fixture.advance(const Duration(seconds: 1));

      final snapshot = fixture.source.current.execution!;

      expect(snapshot.regular_files, 3);
      expect(snapshot.directories, 1);
      expect(snapshot.other_entries, 1);
      expect(snapshot.observed_entries, 5);
      expect(snapshot.inspection_issues, 1);
      expect(snapshot.total_observations, 6);
      expect(snapshot.known_logical_sizes, 2);
      expect(snapshot.missing_logical_sizes, 1);
      expect(snapshot.logical_bytes, 1024);
      expect(snapshot.latest_path!.value, '/workspace/inaccessible');
      expect(snapshot.elapsed, const Duration(seconds: 1));
      expect(snapshot.observations_per_second, 6);

      execution.finish(ExecutionTelemetryStatus.completed);
    });

    test('does not publish an immutable snapshot for every observation', () {
      final fixture = TelemetryFixture();

      addTearDown(fixture.close);

      final execution = fixture.source.begin();

      final initial = fixture.source.current;

      final observation = observed('/workspace/repeated', size: 1);

      for (var index = 0; index < 50000; index++) {
        execution.consume(observation);
      }

      expect(fixture.source.current, same(initial));
      expect(initial.execution!.total_observations, 0);

      fixture.advance(const Duration(seconds: 1));

      final updated = fixture.source.current;

      expect(updated, isNot(same(initial)));
      expect(updated.execution!.observed_entries, 50000);
      expect(updated.execution!.logical_bytes, 50000);
      expect(updated.execution!.observations_per_second, 50000);

      // Historical immutable values must not change after new observations.
      expect(initial.execution!.observed_entries, 0);

      execution.finish(ExecutionTelemetryStatus.completed);
    });

    test('reports interval throughput independently of average throughput', () {
      final fixture = TelemetryFixture();

      addTearDown(fixture.close);

      final execution = fixture.source.begin();

      execution.consume(observed('/first', size: 1));
      execution.consume(observed('/second', size: 1));

      fixture.advance(const Duration(milliseconds: 250));

      final first = fixture.source.current.execution!;

      expect(first.observations_per_second, 8);
      expect(first.average_observations_per_second, 8);

      // No new observations occur during the next interval.
      fixture.advance(const Duration(milliseconds: 750));

      final second = fixture.source.current.execution!;

      expect(second.is_active, isTrue);
      expect(second.observations_per_second, 0);
      expect(second.average_observations_per_second, 2);
      expect(second.elapsed, const Duration(seconds: 1));

      execution.finish(ExecutionTelemetryStatus.completed);
    });

    test('zero-duration throughput remains unavailable', () {
      final fixture = TelemetryFixture();

      addTearDown(fixture.close);

      final execution = fixture.source.begin();

      execution.consume(observed('/file', size: 10));

      execution.finish(ExecutionTelemetryStatus.completed);

      final snapshot = fixture.source.current.execution!;

      expect(snapshot.total_observations, 1);
      expect(snapshot.elapsed, Duration.zero);
      expect(snapshot.observations_per_second, isNull);
      expect(snapshot.average_observations_per_second, isNull);
    });

    test('terminal publication includes measurements since the last tick', () {
      final fixture = TelemetryFixture();

      addTearDown(fixture.close);

      final execution = fixture.source.begin();

      execution.consume(observed('/first', size: 10));

      fixture.advance(const Duration(milliseconds: 250));

      execution.consume(observed('/second', size: 20));

      fixture.advance(const Duration(milliseconds: 100), publish: false);

      execution.finish(ExecutionTelemetryStatus.completed);

      final terminal = fixture.source.current;

      expect(terminal.execution!.logical_bytes, 30);
      expect(terminal.execution!.total_observations, 2);
      expect(terminal.execution!.sample_observations, 1);
      expect(terminal.execution!.elapsed, const Duration(milliseconds: 350));

      expect(fixture.timer!.isActive, isFalse);

      fixture.advance(const Duration(seconds: 10));

      expect(fixture.source.current, same(terminal));
    });
  });

  group('Authoritative telemetry lifecycle', () {
    for (final status in [
      ExecutionTelemetryStatus.completed,
      ExecutionTelemetryStatus.cancelled,
      ExecutionTelemetryStatus.failed,
    ]) {
      test(
        'retains ${status.name} without ending domain observation',
        () async {
          final fixture = TelemetryFixture();

          final states = <TelemetryState>[];
          var ended = false;

          final subscription = fixture.source.observe().listen(
            states.add,
            onDone: () {
              ended = true;
            },
          );

          addTearDown(() async {
            await subscription.cancel();
            await fixture.close();
          });

          await settle_observation();

          expect(states.single.execution, isNull);

          final execution = fixture.source.begin();

          await settle_observation();

          expect(states.last.is_active, isTrue);

          execution.consume(observed('/file', size: 10));

          execution.finish(status);

          await settle_observation();

          expect(states.last.execution!.status, status);
          expect(states.last.execution!.total_observations, 1);
          expect(ended, isFalse);
          expect(fixture.timer!.isActive, isFalse);

          // A newly attached observer obtains the retained terminal value.
          final late_state = await fixture.source.observe().first;

          expect(late_state, same(fixture.source.current));

          expect(
            () => execution.consume(observed('/late', size: 1)),
            throwsStateError,
          );

          expect(() => execution.finish(status), throwsStateError);

          expect(fixture.source.begin, throwsStateError);

          fixture.source.retire();

          await settle_observation();

          expect(states.last.execution, isNull);

          final next = fixture.source.begin();

          expect(next.execution_id, greaterThan(execution.execution_id));

          next.finish(ExecutionTelemetryStatus.completed);
        },
      );
    }

    test('rejects premature retirement and nonterminal outcomes', () {
      final fixture = TelemetryFixture();

      addTearDown(fixture.close);

      final execution = fixture.source.begin();

      expect(fixture.source.retire, throwsStateError);

      expect(
        () => execution.finish(ExecutionTelemetryStatus.active),
        throwsArgumentError,
      );

      expect(execution.is_active, isTrue);

      execution.finish(ExecutionTelemetryStatus.cancelled);
    });

    test('paused observers retain only the latest pending snapshot', () async {
      final fixture = TelemetryFixture();

      final states = <TelemetryState>[];

      final subscription = fixture.source.observe().listen(states.add);

      addTearDown(() async {
        await subscription.cancel();
        await fixture.close();
      });

      await settle_observation();

      expect(states.length, 1);

      subscription.pause();

      final execution = fixture.source.begin();

      for (var index = 0; index < 100; index++) {
        execution.consume(observed('/file', size: 1));

        fixture.advance(const Duration(milliseconds: 250));
      }

      execution.finish(ExecutionTelemetryStatus.completed);

      await settle_observation();

      expect(states.length, 1);

      subscription.resume();

      await settle_observation();

      expect(states.length, 2);
      expect(states.last.execution!.total_observations, 100);
      expect(states.last.execution!.status, ExecutionTelemetryStatus.completed);
    });

    test(
      'clock failure invalidates observation, not execution outcome',
      () async {
        final fixture = TelemetryFixture();

        final failure = Completer<Object>();

        final subscription = fixture.source.observe().listen(
          (_) {},
          onError: (Object error, StackTrace stack_trace) {
            failure.complete(error);
          },
        );

        addTearDown(() async {
          await subscription.cancel();
          await fixture.close();
        });

        final execution = fixture.source.begin();

        fixture.advance(const Duration(seconds: 1));

        fixture.now = Duration.zero;

        fixture.timer!.fire();

        expect(await failure.future, isA<StateError>());
        expect(fixture.timer!.isActive, isFalse);
        expect(execution.is_active, isTrue);

        expect(() => fixture.source.current, throwsStateError);

        // The execution owner can still establish its actual outcome.
        execution.finish(ExecutionTelemetryStatus.completed);

        expect(execution.is_active, isFalse);
      },
    );

    test(
      'source closure stops publication without fabricating an outcome',
      () async {
        final fixture = TelemetryFixture();

        final execution = fixture.source.begin();

        await fixture.close();

        expect(fixture.timer!.isActive, isFalse);

        expect(
          () => execution.consume(observed('/file', size: 1)),
          throwsStateError,
        );

        expect(fixture.source.begin, throwsStateError);

        expect(await fixture.source.observe().toList(), isEmpty);
      },
    );

    test('rejects an invalid publication interval', () {
      expect(
        () => TelemetrySource(snapshot_interval: Duration.zero),
        throwsArgumentError,
      );
    });
  });
}
