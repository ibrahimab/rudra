import 'dart:async';

import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

/// Checks ordered fan-out, synchronous completion and asynchronous failure
/// propagation.
void main() {
  group('Observation consumer composition', () {
    test('delivers the same observation synchronously in order', () {
      final observation = _observation();
      final calls = <String>[];

      final consume = compose_observation_consumers([
        (value) {
          expect(value, same(observation));
          calls.add('telemetry');
        },
        (value) {
          expect(value, same(observation));
          calls.add('analysis');
        },
      ]);

      final completion = consume(observation);

      expect(completion is Future<void>, isFalse);
      expect(calls, ['telemetry', 'analysis']);
    });

    test('defensively copies the consumer composition', () {
      final calls = <String>[];

      final consumers = <TraversalObservationConsumer>[
        (_) {
          calls.add('original');
        },
      ];

      final consume = compose_observation_consumers(consumers);

      consumers.clear();

      consume(_observation());

      expect(calls, ['original']);
    });

    test('supports an empty synchronous composition', () {
      final consume = compose_observation_consumers([]);

      final completion = consume(_observation());

      expect(completion is Future<void>, isFalse);
    });

    test('awaits asynchronous consumers sequentially', () async {
      final calls = <String>[];

      final first = Completer<void>();
      final second = Completer<void>();
      final second_started = Completer<void>();

      final consume = compose_observation_consumers([
        (_) {
          calls.add('first');

          return first.future;
        },
        (_) {
          calls.add('second');

          second_started.complete();

          return second.future;
        },
        (_) {
          calls.add('third');
        },
      ]);

      final pending = consume(_observation());

      expect(calls, ['first']);

      first.complete();

      await second_started.future;

      expect(calls, ['first', 'second']);

      second.complete();

      await pending;

      expect(calls, ['first', 'second', 'third']);
    });

    test('propagates synchronous failures unchanged', () {
      final failure = StateError('Consumer failed.');

      final consume = compose_observation_consumers([
        (_) => throw failure,
        (_) => fail('Subsequent consumer must not execute.'),
      ]);

      expect(() => consume(_observation()), throwsA(same(failure)));
    });

    test('propagates asynchronous failures unchanged', () async {
      final failure = StateError('Asynchronous consumer failed.');

      final consume = compose_observation_consumers([
        (_) async {
          throw failure;
        },
        (_) => fail('Subsequent consumer must not execute.'),
      ]);

      await expectLater(
        Future<void>.sync(() => consume(_observation())),
        throwsA(same(failure)),
      );
    });

    test('propagates failures following asynchronous consumers', () async {
      final failure = StateError('Subsequent consumer failed.');

      final consume = compose_observation_consumers([
        (_) async {},
        (_) => throw failure,
        (_) => fail('Subsequent consumer must not execute.'),
      ]);

      await expectLater(
        Future<void>.sync(() => consume(_observation())),
        throwsA(same(failure)),
      );
    });
  });
}

/// Returns an immutable synthetic regular-file observation.
///
/// Performs no filesystem I/O.
FilesystemObservation _observation() {
  return FilesystemObservation.success(
    FilesystemEntry(
      path: TargetPath('/workspace/file'),
      kind: FilesystemEntryKind.regularFile,
      metadata: FilesystemMetadata(logical_size_bytes: 1024),
    ),
  );
}
