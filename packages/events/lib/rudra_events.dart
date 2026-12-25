/// Transient synchronous publication. See rudra_state.dart for latest values.
library;

import 'dart:async';
import 'dart:developer' as developer;

/// Borrowed, publication-only channel resolved for the declared type [T].
sealed class EventPublisher<T extends Object> {
  /// Delivers [value] by reference. Late calls after disposal are harmless.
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
  /// Attaches synchronous [receive] to exactly [T] until cancellation.
  EventSubscription subscribe<T extends Object>(
    FutureOr<void> Function(T) receive,
  );
}

/// One attachment, even when the same callback was registered twice.
final class EventSubscription {
  EventSubscription._(this._remove);
  void Function()? _remove;

  /// Stops future and pending deliveries immediately. Safe to repeat.
  void cancel() {
    final remove = _remove;
    _remove = null;
    remove?.call();
  }
}

/// Owns one live channel per exact generic type, with no replay or buffering.
///
/// Synchronous callbacks execute in registration order. Additions see the
/// next publication, including nested publication. Nested calls run depth
/// first. Cancellation skips pending callbacks even in an outer call.
/// Use an awaited processing pipeline for work that must succeed.
///
/// ```dart
/// final events = EventRegistry();
/// final messages = events.publisher<String>();
/// final subscription = events.subscribe<String>(print);
/// messages.publish('ready');
/// subscription.cancel();
/// events.dispose();
/// ```
final class EventRegistry implements EventPublishers, EventSubscriptions {
  /// Reports isolated subscription errors to [on_failure] or the developer log.
  EventRegistry({void Function(Object, StackTrace)? on_failure})
    : _on_failure = on_failure ?? _log;

  final void Function(Object, StackTrace) _on_failure;
  final _channels = <Type, _Channel<Object>>{};
  bool _closed = false;
  bool _diagnosing = false;

  @override
  EventPublisher<T> publisher<T extends Object>() => _channel<T>();

  _Channel<T> _channel<T extends Object>() {
    if (_closed) throw StateError('Event registry is closed.');
    return _channels.putIfAbsent(T, () => _Channel<T>(_diagnose))
        as _Channel<T>;
  }

  /// Attaches [receive] to exactly [T]. Returns an independent cancellation
  /// handle. Declared asynchronous consumers are rejected. A disguised future
  /// detaches the consumer and reports a contract violation.
  @override
  EventSubscription subscribe<T extends Object>(
    FutureOr<void> Function(T) receive,
  ) {
    if (receive is Future<void> Function(T) && receive is! Never Function(T)) {
      throw ArgumentError('Subscriptions require synchronous callbacks.');
    }
    return _channel<T>().attach(receive);
  }

  /// Revokes all handles and refuses further acquisition. Idempotent.
  void dispose() {
    _closed = true;
    for (final channel in _channels.values) {
      channel.clear();
    }
    _channels.clear();
  }

  void _diagnose(Object error, StackTrace stack) {
    if (_diagnosing) return;
    _diagnosing = true;
    try {
      _on_failure(error, stack);
    } catch (_) {
      // A diagnostic failure cannot change the producer's decision.
    } finally {
      _diagnosing = false;
    }
  }

  static void _log(Object error, StackTrace stack) => developer.log(
    'Subscriber failed.',
    name: 'rudra.events',
    error: error,
    stackTrace: stack,
  );
}

final class _Channel<T extends Object> implements EventPublisher<T> {
  _Channel(this._diagnose);
  final void Function(Object, StackTrace) _diagnose;
  List<_Listener<T>> _listeners = const [];

  @override
  bool get has_subscribers => _listeners.isNotEmpty;

  EventSubscription attach(FutureOr<void> Function(T) receive) {
    final listener = _Listener<T>(receive);
    // Only writers copy the list. In-flight readers also see cancellation.
    _listeners = [..._listeners, listener];
    return listener.subscription = EventSubscription._(() {
      listener.active = false;
      _listeners = [..._listeners]..remove(listener);
    });
  }

  @override
  void publish(T value) {
    final current = _listeners;
    if (current.isEmpty) return;
    for (var index = 0; index < current.length; index++) {
      final listener = current[index];
      if (!listener.active) continue;
      try {
        final completion = listener.receive(value);
        if (completion is Future<void>) {
          listener.subscription.cancel();
          completion.ignore();
          throw StateError('Synchronous subscriber returned a Future.');
        }
      } catch (error, stack) {
        _diagnose(error, stack);
      }
    }
  }

  void clear() {
    for (final listener in _listeners) {
      listener.active = false;
      listener.subscription._remove = null;
    }
    _listeners = const [];
  }
}

final class _Listener<T> {
  _Listener(this.receive);
  final FutureOr<void> Function(T) receive;
  late final EventSubscription subscription;
  bool active = true;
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
