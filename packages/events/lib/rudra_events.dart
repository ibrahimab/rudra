/// Ordered asynchronous observation. See rudra_state.dart for latest values.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:developer' as developer;

part 'src/event_sequence.dart';
part 'src/event_subscription.dart';

/// Borrowed publication-only channel resolved for the declared type [T].
sealed class EventPublisher<T extends Object> {
  /// Admits [value] by reference without invoking listeners. Inert after retirement.
  void publish(T value);

  /// Whether any subscriber currently needs a value on this channel.
  bool get has_subscribers;
}

/// Resolves publishers without granting registration or disposal capabilities.
abstract interface class EventPublishers {
  /// Returns the stable channel for exactly [T]. Resolve once per producer.
  EventPublisher<T> publisher<T extends Object>();
}

/// Borrowed registration capability for consumers of domain facts.
abstract interface class EventSubscriptions {
  /// Attaches [receive] to exactly [T]. Each call gets an independent FIFO
  /// unless a shared [sequence] is supplied. [on_loss] receives admission
  /// failures and explicit discards, including during forced shutdown.
  EventSubscription subscribe<T extends Object>(
    FutureOr<void> Function(T) receive, {
    EventSequence? sequence,
    FutureOr<void> Function(EventLoss)? on_loss,
  });

  /// Attaches one ordered consumer to contiguous batches of [T]. Each
  /// [receive] borrows an unmodifiable, nonempty view of the existing values.
  /// A short tail never waits for a full batch. [sequence] and [on_loss]
  /// have the same semantics as [subscribe]. A failed callback fails its
  /// entire batch. Use this for consumer-owned bulk or isolate adapters.
  EventSubscription subscribe_batches<T extends Object>(
    FutureOr<void> Function(List<T>) receive, {
    EventSequence? sequence,
    FutureOr<void> Function(EventLoss)? on_loss,
  });
}

/// Owns one stable channel per exact type. No replay or durable storage.
///
/// Publication fixes eligibility. Each consumer runs later, in order, and
/// can await its own work. CPU work still shares the publishing isolate.
/// Use required processing instead for work whose failure must propagate.
///
/// ```dart
/// final events = EventRegistry();
/// final messages = events.publisher<String>();
/// final handle = events.subscribe<String>(print);
/// messages.publish('ready');
/// events.retire();
/// await handle.done;
/// ```
final class EventRegistry implements EventPublishers, EventSubscriptions {
  /// Reports isolated errors to [on_failure] or the developer log.
  EventRegistry({FutureOr<void> Function(Object, StackTrace)? on_failure})
    : _on_failure = on_failure ?? _log;

  final FutureOr<void> Function(Object, StackTrace) _on_failure;
  final _channels = <Type, _Channel<Object>>{};
  final _owned = <EventSubscription>{};
  final _done = Completer<void>();
  bool _closed = false;
  int _lost = 0;

  /// Number of individual deliveries rejected or explicitly discarded.
  int get lost => _lost;

  /// True once acquisitions and publication have stopped.
  bool get is_retired => _closed;

  /// Completes after retirement and settlement of all owned callbacks.
  Future<void> get done => _done.future;

  @override
  EventPublisher<T> publisher<T extends Object>() => _channel<T>();

  _Channel<T> _channel<T extends Object>() {
    if (_closed) throw StateError('Event registry is closed.');
    return _channels.putIfAbsent(T, () => _Channel<T>()) as _Channel<T>;
  }

  /// Returns an independent handle. Failures are diagnosed and the next
  /// value remains eligible after [receive] returns or its future settles.
  @override
  EventSubscription subscribe<T extends Object>(
    FutureOr<void> Function(T) receive, {
    EventSequence? sequence,
    FutureOr<void> Function(EventLoss)? on_loss,
  }) {
    return _attach<T>(receive, null, sequence, on_loss);
  }

  @override
  EventSubscription subscribe_batches<T extends Object>(
    FutureOr<void> Function(List<T>) receive, {
    EventSequence? sequence,
    FutureOr<void> Function(EventLoss)? on_loss,
  }) => _attach<T>(null, receive, sequence, on_loss);

  EventSubscription _attach<T extends Object>(
    FutureOr<void> Function(T)? receive,
    FutureOr<void> Function(List<T>)? batch,
    EventSequence? sequence,
    FutureOr<void> Function(EventLoss)? on_loss,
  ) {
    final channel = _channel<T>();
    final handle = EventSubscription._(
      this,
      sequence ?? EventSequence(),
      channel._detach,
      on_loss,
    );
    channel.attach((receive: receive, batch: batch, subscription: handle));
    _owned.add(handle);
    return handle;
  }

  /// Waits for the currently accepted prefix, including retiring handles.
  /// Later publications are independent. Call from outside the callbacks.
  Future<void> drain() async =>
      Future.wait([for (final handle in _owned) handle.drain()]);

  /// Stops admission immediately. Pending callbacks continue independently.
  void retire() {
    if (_closed) return;
    _closed = true;
    for (final channel in _channels.values) {
      channel.clear();
    }
    _channels.clear();
    for (final handle in _owned.toList()) {
      handle._remove = null;
      handle._settle();
    }
    _check_done();
  }

  /// Gracefully retires this owner. Use [done] to join explicitly.
  void dispose() => retire();

  /// Retires and discards queued deliveries. Returns the number newly
  /// discarded. An already running callback always owns its completion.
  int abort() {
    retire();
    var discarded = 0;
    for (final handle in _owned.toList()) {
      discarded += handle.discard();
    }
    return discarded;
  }

  void _check_done() {
    if (_closed && _owned.isEmpty && !_done.isCompleted) _done.complete();
  }

  void _diagnose(Object error, StackTrace stack) {
    try {
      final result = _on_failure(error, stack);
      if (result is Future<void>) result.ignore();
    } catch (_) {
      // A diagnostic failure cannot change the producer's decision.
    }
  }

  static void _log(Object error, StackTrace stack) => developer.log(
    'Subscriber failed.',
    name: 'rudra.events',
    error: error,
    stackTrace: stack,
  );
}

// Preserve the typed records and immutable listener snapshots. Only a
// segment boundary visits listeners, even for large contiguous bursts.
typedef _Listener<T> = ({
  FutureOr<void> Function(T)? receive,
  FutureOr<void> Function(List<T>)? batch,
  EventSubscription subscription,
});

final class _Channel<T extends Object> implements EventPublisher<T> {
  List<_Listener<T>> _listeners = const [];
  _Segment<T>? _open;

  @override
  bool get has_subscribers => _listeners.isNotEmpty;

  void attach(_Listener<T> listener) {
    _open?.seal();
    _listeners = List.unmodifiable([..._listeners, listener]);
  }

  void _detach(EventSubscription subscription) {
    _open?.seal();
    _listeners = List.unmodifiable(
      _listeners.where((item) => !identical(item.subscription, subscription)),
    );
  }

  @override
  void publish(T value) {
    final current = _listeners;
    if (current.isEmpty) return;
    try {
      final open = _open;
      if (open != null) {
        open.values.add(value);
        if (open.values.length == _Segment.capacity) open.seal();
        return;
      }
      _start(value, current);
    } catch (error, stack) {
      // Best effort when allocation itself fails. VM termination cannot
      // guarantee even a diagnostic. Never retry a partially delivered fact.
      _open?.seal();
      for (final listener in current) {
        listener.subscription._loss(1, error, stack);
      }
    }
  }

  void _start(T value, List<_Listener<T>> current) {
    final segment = _open = _Segment<T>(this, value);
    for (var index = 0; index < current.length; index++) {
      final listener = current[index];
      try {
        listener.subscription._accept(_Run<T>(segment, listener));
      } catch (error, stack) {
        // A failed queue reservation cannot invalidate other reservations.
        segment.seal();
        listener.subscription._loss(1, error, stack);
      }
    }
  }

  void clear() {
    _open?.seal();
    _listeners = const [];
  }
}

/// Combines two independently owned publication scopes, resolving both
/// channels once. Useful when one execution also has a session-local audience.
///
/// ```dart
/// final publishers = JoinedPublishers(host, session);
/// final counts = publishers.publisher<int>();
/// counts.publish(3);
/// ```
final class JoinedPublishers implements EventPublishers {
  /// Borrows [first] and [second] in delivery order.
  JoinedPublishers(this.first, this.second);

  /// First publication scope.
  final EventPublishers first;

  /// Second publication scope.
  final EventPublishers second;

  final _channels = <Type, EventPublisher<Object>>{};

  @override
  EventPublisher<T> publisher<T extends Object>() => _channels.putIfAbsent(
    T,
    () => _Joined<T>(first.publisher<T>(), second.publisher<T>()),
  ) as EventPublisher<T>;
}

final class _Joined<T extends Object> implements EventPublisher<T> {
  _Joined(this._first, this._second);
  final EventPublisher<T> _first;
  final EventPublisher<T> _second;

  @override
  bool get has_subscribers => _first.has_subscribers || _second.has_subscribers;

  @override
  void publish(T value) {
    _first.publish(value);
    _second.publish(value);
  }
}
