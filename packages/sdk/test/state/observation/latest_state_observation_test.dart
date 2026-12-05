import 'dart:async';

import 'package:rudra_sdk/src/state/observation/latest_state_observation.dart';
import 'package:test/test.dart';

/// Verifies one pending value per listener, cancellation, invalidation and late
/// attachment.
void main() {
  group('LatestStateObservation', () {
    test('new observers receive the latest established value', () async {
      final observation = LatestStateObservation<int>(0);

      addTearDown(observation.close);

      observation.publish(10);

      expect(await observation.observe().first, 10);

      observation.publish(20);

      expect(await observation.observe().first, 20);
      expect(observation.current, 20);
    });

    test('offers values outside the publisher call stack', () async {
      final observation = LatestStateObservation<int>(0);

      final values = <int>[];

      final subscription = observation.observe().listen(values.add);

      addTearDown(() async {
        await subscription.cancel();
        await observation.close();
      });

      expect(values, isEmpty);

      await _settle();

      expect(values, [0]);

      observation.publish(1);

      expect(values, [0]);

      await _settle();

      expect(values, [0, 1]);
    });

    test(
      'paused subscribers coalesce independently of live subscribers',
      () async {
        final observation = LatestStateObservation<int>(0);

        final paused_values = <int>[];
        final live_values = <int>[];

        final paused = observation.observe().listen(paused_values.add);
        final live = observation.observe().listen(live_values.add);

        addTearDown(() async {
          await paused.cancel();
          await live.cancel();
          await observation.close();
        });

        await _settle();

        paused.pause();

        for (var value = 1; value <= 10; value++) {
          observation.publish(value);

          await _settle();
        }

        expect(paused_values, [0]);

        expect(live_values, List.generate(11, (index) => index));

        paused.resume();

        await _settle();

        expect(paused_values, [0, 10]);
      },
    );

    test('cancellation discards already scheduled delivery', () async {
      final observation = LatestStateObservation<int>(0);

      final values = <int>[];

      final subscription = observation.observe().listen(values.add);

      addTearDown(observation.close);

      await _settle();

      observation.publish(1);

      await subscription.cancel();

      await _settle();

      expect(values, [0]);
    });

    test('retains the first authoritative failure', () async {
      final observation = LatestStateObservation<int>(0);

      addTearDown(observation.close);

      final failure = StateError('Authoritative observation failed.');

      final received = Completer<Object>();

      final subscription = observation.observe().listen(
        (_) {},
        onError: (Object error, StackTrace stack_trace) {
          received.complete(error);
        },
      );

      addTearDown(subscription.cancel);

      await _settle();

      observation.invalidate(failure, StackTrace.current);

      observation.invalidate(
        StateError('Subsequent failure.'),
        StackTrace.current,
      );

      expect(await received.future, same(failure));

      expect(() => observation.current, throwsA(same(failure)));

      expect(() => observation.publish(1), throwsA(same(failure)));

      await expectLater(observation.observe().first, throwsA(same(failure)));
    });

    test('close waits for paused subscription termination', () async {
      final observation = LatestStateObservation<int>(0);

      final subscription = observation.observe().listen((_) {});

      addTearDown(() async {
        await subscription.cancel();
        await observation.close();
      });

      await _settle();

      subscription.pause();

      var closed = false;

      final closing = observation.close().then((_) {
        closed = true;
      });

      await _settle();

      expect(closed, isFalse);

      await subscription.cancel();

      await closing;

      expect(closed, isTrue);
      expect(await observation.observe().toList(), isEmpty);
      expect(() => observation.publish(1), throwsStateError);
    });
  });
}

/// Allows scheduled stream delivery and microtasks to settle.
Future<void> _settle() => Future<void>.delayed(Duration.zero);
