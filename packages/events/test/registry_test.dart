import 'dart:async';

import 'package:rudra_events/rudra_events.dart';
import 'package:test/test.dart';

void main() {
  test(
    'declared generic channel excludes unrelated and supertype subscriptions',
    () async {
      final registry = EventRegistry();
      final numbers = registry.publisher<num>();
      final values = <Object>[];
      registry.subscribe<Object>((_) => values.add('object'));
      registry.subscribe<int>((_) => values.add('int'));
      numbers.publish(1);
      expect(numbers.has_subscribers, isFalse);
      registry.subscribe<num>(values.add);
      numbers.publish(2);
      await registry.drain();
      await registry.drain();
      expect(values, [2]);
    },
  );

  test(
    'late, duplicate, independently cancellable registrations and identity',
    () async {
      final registry = EventRegistry();
      final channel = registry.publisher<Object>();
      final values = <Object>[];
      final value = Object();
      final first = registry.subscribe<Object>(values.add);
      final second = registry.subscribe<Object>(values.add);
      channel.publish(value);
      first
        ..cancel()
        ..cancel();
      channel.publish(value);
      second.cancel();
      channel.publish(value);
      expect(channel.has_subscribers, isFalse);
      registry.subscribe<Object>(values.add);
      expect(registry.publisher<Object>(), same(channel));
      channel.publish(value);
      await registry.drain();
      expect(values, List.filled(4, value));
    },
  );

  test(
    'a widened publisher still checks the channel type before delivery',
    () async {
      final registry = EventRegistry();
      addTearDown(registry.dispose);
      final EventPublisher<num> widened = registry.publisher<int>();
      final values = <num>[];
      registry.subscribe<int>(values.add);
      expect(() => widened.publish(1.5), throwsA(isA<TypeError>()));
      widened.publish(2);
      await registry.drain();
      expect(values, [2]);
    },
  );

  test(
    'a blocked consumer cannot hold production, a peer or retirement',
    () async {
      final events = EventRegistry();
      final numbers = events.publisher<int>();
      final slow = <int>[];
      final fast = <int>[];
      final started = Completer<void>();
      final release = Completer<void>();
      final blocked = events.subscribe<int>((value) async {
        slow.add(value);
        if (value == 0) {
          started.complete();
          await release.future;
        }
      });
      final independent = events.subscribe<int>(fast.add);
      numbers.publish(0);
      expect(slow, isEmpty);
      await started.future;
      // Cross both segment and turn boundaries.
      final expected = List.generate(5000, (index) => index);
      for (final value in expected.skip(1)) {
        numbers.publish(value);
      }
      await independent.drain();
      expect(fast, expected);
      expect(slow, [0]);
      events.retire();
      await independent.done;
      expect(numbers.has_subscribers, isFalse);
      numbers.publish(-1);
      expect(blocked.is_active, isFalse);
      expect(events.publisher<int>, throwsStateError);
      expect(() => events.subscribe<int>(print), throwsStateError);
      release.complete();
      await blocked.done;
      expect(slow, expected);
      await events.done;
      expect(events.lost, 0);
    },
  );

  test(
    'nested publication follows the accepted prefix and fresh membership',
    () async {
      final events = EventRegistry();
      final channel = events.publisher<int>();
      final a = <int>[];
      final b = <int>[];
      final late = <int>[];
      final order = EventSequence();
      late EventSubscription pending;
      events.subscribe<int>((value) {
        a.add(value);
        if (value == 1) {
          pending.cancel();
          events.subscribe<int>(late.add);
          channel.publish(3);
        }
      }, sequence: order);
      pending = events.subscribe<int>(b.add, sequence: order);
      channel
        ..publish(1)
        ..publish(2);
      await order.drain();
      events.dispose();
      await events.done;
      expect(a, [1, 2, 3]);
      expect(b, [1, 2]);
      expect(late, [3]);
    },
  );

  test(
    'one sequence orders types, duplicates, joined scopes and markers',
    () async {
      final host = EventRegistry();
      final session = EventRegistry();
      final joined = JoinedPublishers(host, session);
      final number = joined.publisher<int>();
      final label = joined.publisher<String>();
      expect(joined.publisher<int>(), same(number));
      final order = EventSequence();
      final calls = <String>[];
      final release = Completer<void>();
      final started = Completer<void>();
      host.subscribe<int>((n) async {
        if (n == 1) {
          started.complete();
          await release.future;
        }
        calls.add('host$n');
      }, sequence: order);
      host.subscribe<int>((n) => calls.add('dup$n'), sequence: order);
      session.subscribe<int>((n) => calls.add('session$n'), sequence: order);
      session.subscribe<String>(calls.add, sequence: order);
      number
        ..publish(1)
        ..publish(2);
      label.publish('end');
      session.retire();
      final mark = order.schedule(() => calls.add('mark'));
      number.publish(3);
      await started.future;
      expect(calls, isEmpty);
      release.complete();
      await mark;
      await order.drain();
      expect(calls, [
        'host1',
        'dup1',
        'session1',
        'host2',
        'dup2',
        'session2',
        'end',
        'mark',
        'host3',
        'dup3',
      ]);
      await session.done;
      host.dispose();
      await host.done;
    },
  );

  test('batch delivery seals short tails, orders futures and protects shared values', () async {
    final registry = EventRegistry();
    final numbers = registry.publisher<int>();
    final gate = Completer<void>();
    final started = Completer<void>();
    final batches = <List<int>>[];
    final peer = <int>[];
    final grouped = registry.subscribe_batches<int>((batch) async {
      batches.add(batch);
      if (batches.length == 1) {
        started.complete();
        await gate.future;
      }
    });
    final independent = registry.subscribe<int>(peer.add);
    numbers
      ..publish(1)
      ..publish(2);
    final cut = grouped.drain();
    numbers.publish(3);
    registry.retire();
    await started.future;
    await independent.done;
    expect(peer, [1, 2, 3]);
    expect(batches.single, [1, 2]);
    expect(() => batches.first[0] = 4, throwsUnsupportedError);
    gate.complete();
    await cut;
    await registry.done;
    expect(batches, [
      [1, 2],
      [3],
    ]);
  });

  test('barriers exclude subsequent blocked work', () async {
    final registry = EventRegistry();
    final publisher = registry.publisher<int>();
    final gate = Completer<void>();
    final seen = <int>[];
    final handle = registry.subscribe<int>((n) async {
      if (n == 2) await gate.future;
      seen.add(n);
    });
    publisher.publish(1);
    final prefix = handle.drain();
    final all = registry.drain();
    publisher.publish(2);
    await Future.wait([prefix, all]);
    expect(seen, [1]);
    handle.cancel();
    gate.complete();
    await handle.done;
    expect(seen, [1, 2]);
  });

  test(
    'self-cancellation and recursive diagnostics preserve accepted work',
    () async {
      final seen = <int>[];
      final peer = <int>[];
      late EventPublisher<int> channel;
      final registry = EventRegistry(on_failure: (_, _) => channel.publish(2));
      channel = registry.publisher<int>();
      late EventSubscription self;
      self = registry.subscribe<int>((value) {
        seen.add(value);
        self.cancel();
        if (value == 1) throw StateError('listener failure');
      });
      registry.subscribe<int>(peer.add);
      channel
        ..publish(1)
        ..publish(3);
      await self.done;
      await registry.drain();
      expect(seen, [1, 3]);
      expect(peer, [1, 3, 2]);
    },
  );

  test('synchronous and asynchronous failures do not poison a FIFO', () async {
    final failures = <Object>[];
    final registry = EventRegistry(
      on_failure: (error, _) async {
        failures.add(error);
        throw StateError('diagnostic failure');
      },
    );
    final seen = <int>[];
    registry.subscribe<int>((_) => throw Exception('bad listener'));
    FutureOr<void> hidden(int n) {
      if (n == 1) return Future<void>.error('late');
      seen.add(n);
    }

    registry.subscribe<int>(hidden);
    final peer = <int>[];
    registry.subscribe<int>(peer.add);
    registry.publisher<int>()
      ..publish(1)
      ..publish(2);
    registry.dispose();
    await registry.done;
    expect(peer, [1, 2]);
    expect(seen, [2]);
    expect(failures, hasLength(3));
  });

  test(
    'forced shutdown accounts for queued calls and waits for in-flight work',
    () async {
      final losses = <EventLoss>[];
      final registry = EventRegistry();
      final channel = registry.publisher<int>();
      final gate = Completer<void>();
      final started = Completer<void>();
      final seen = <int>[];
      final handle = registry.subscribe<int>((n) async {
        seen.add(n);
        started.complete();
        await gate.future;
      }, on_loss: losses.add);
      channel
        ..publish(1)
        ..publish(2);
      await started.future;
      channel.publish(3);
      var settled = false;
      final prefix = handle.drain().then((_) => settled = true);
      registry.dispose();
      expect(registry.abort(), 2);
      expect(registry.abort(), 0);
      await Future<void>.value();
      expect(settled, isFalse);
      gate.complete();
      await registry.done;
      await prefix;
      expect(seen, [1]);
      expect(registry.lost, 2);
      expect(handle.lost, 2);
      expect(losses.single.count, 2);
    },
  );

  test('discard inside a callback preserves independent duplicates', () async {
    final events = EventRegistry();
    final order = EventSequence();
    late EventSubscription self;
    final seen = <int>[];
    self = events.subscribe<int>((n) {
      seen.add(-n);
      self.discard();
    }, sequence: order);
    events.subscribe<int>(seen.add, sequence: order);
    events.publisher<int>()
      ..publish(1)
      ..publish(2);
    events.retire();
    await events.done;
    expect(seen, [-1, 1, 2]);
    expect(self.lost, 1);
  });

  test('a rejected timer reservation is observable and isolated', () async {
    final failures = <Object>[];
    final events = EventRegistry(on_failure: (error, _) => failures.add(error));
    final channel = events.publisher<int>();
    final peer = <int>[];
    final first = <int>[];
    events.subscribe<int>(peer.add);
    channel.publish(1);
    final handle = events.subscribe<int>(first.add);
    runZoned(
      () => channel.publish(2),
      zoneSpecification: ZoneSpecification(
        createTimer: (_, _, _, _, _) =>
            throw StateError('scheduler unavailable'),
      ),
    );
    channel.publish(3);
    events.retire();
    await events.done;
    expect(first, [3]);
    expect(peer, [1, 2, 3]);
    expect(handle.lost, 1);
    expect((failures.single as EventLoss).cause, isStateError);
  });
}
