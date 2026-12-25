import 'dart:async';

import 'package:rudra_events/rudra_events.dart';
import 'package:test/test.dart';

void main() {
  test(
    'declared generic channel excludes unrelated and supertype subscriptions',
    () {
      final registry = EventRegistry();
      final numbers = registry.publisher<num>();
      final values = <Object>[];
      registry.subscribe<Object>((_) => values.add('object'));
      registry.subscribe<int>((_) => values.add('int'));
      numbers.publish(1);
      expect(numbers.has_subscribers, isFalse);
      registry.subscribe<num>(values.add);
      numbers.publish(2);
      expect(values, [2]);
    },
  );

  test(
    'late, duplicate, independently cancellable registrations and identity',
    () {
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
      expect(values, List.filled(4, value));
    },
  );

  test('nested snapshot sees additions, outer skips cancelled listeners', () {
    final registry = EventRegistry();
    final channel = registry.publisher<int>();
    final calls = <String>[];
    late EventSubscription pending;
    registry.subscribe<int>((n) {
      calls.add('a$n');
      if (n == 1) {
        registry.subscribe<int>((i) => calls.add('c$i'));
        pending.cancel();
        channel.publish(2);
      }
    });
    pending = registry.subscribe<int>((n) => calls.add('pending'));
    registry.subscribe<int>((n) => calls.add('b$n'));
    channel.publish(1);
    expect(calls, ['a1', 'a2', 'b2', 'c2', 'b1']);
  });

  test('failures are isolated even when diagnostics fail', () {
    final failures = <Object>[];
    final registry = EventRegistry(
      on_failure: (error, _) {
        failures.add(error);
        throw StateError('diagnostic failure');
      },
    );
    final seen = <int>[];
    registry.subscribe<int>((_) => throw Exception('bad listener'));
    expect(() => registry.subscribe<int>((_) async {}), throwsArgumentError);
    FutureOr<void> hidden(int _) => Future<void>.error('late');
    registry.subscribe<int>(hidden);
    registry.subscribe<int>(seen.add);
    registry.publisher<int>()
      ..publish(1)
      ..publish(2);
    expect(seen, [1, 2]);
    expect(failures, hasLength(3));
  });

  test(
    'disposal interrupts delivery, revokes publishers and closes admission',
    () {
      final registry = EventRegistry();
      final channel = registry.publisher<int>();
      var count = 0;
      registry.subscribe<int>((_) => registry.dispose());
      final handle = registry.subscribe<int>((_) {
        count++;
      });
      channel
        ..publish(1)
        ..publish(2);
      handle.cancel();
      registry.dispose();
      expect(count, 0);
      expect(() => registry.publisher<int>(), throwsStateError);
      expect(() => registry.subscribe<int>(print), throwsStateError);
    },
  );
}
