import 'dart:async';

/// Narrow publication port for an authoritative boundary emitting [E].
sealed class EventPublisher<E extends Object> {
  /// Delivers [event] to the currently attached hooks.
  void publish(E event);
}

/// Owns a single hook. Removal takes effect even during dispatch.
final class EventHook {
  EventHook._(this._remove);
  void Function()? _remove;

  /// Detaches this hook. Repeated removal has no effect.
  void cancel() {
    _remove?.call();
    _remove = null;
  }
}

/// Ordered, synchronous, in-process hooks for facts of type [E].
///
/// A hook must do bounded synchronous work. Additions take effect on the
/// next publication. Removing a pending hook skips it immediately. Failures
/// and synchronous recursive publication are isolated and reported to the
/// owner. No queue or replay is maintained.
final class EventHooks<E extends Object> implements EventPublisher<E> {
  /// Calls [on_failure] for hook failures, including recursive publication.
  /// Failures of the diagnostic callback are isolated from the producer.
  EventHooks({required this.on_failure});

  /// Diagnostic destination owned by composition.
  final void Function(Object, StackTrace) on_failure;
  List<_Hook<E>> _hooks = const [];
  bool _publishing = false;
  bool _closed = false;

  /// Attaches [receive] for [T] and its subtypes. Returns its removal handle.
  /// Explicitly asynchronous callbacks are rejected at registration. A
  /// FutureOr callback that returns a Future is removed on its first violation.
  EventHook on<T extends E>(FutureOr<void> Function(T) receive) {
    if (_closed) throw StateError('Event hooks are closed.');
    if (receive is Future<void> Function(T)) {
      throw ArgumentError('Event hooks require synchronous callbacks.');
    }
    late final EventHook registration;
    final hook = _Hook<E>((event) {
      if (event is! T) return;
      final completion = receive(event);
      if (completion is Future<void>) {
        registration.cancel();
        completion.ignore();
        throw StateError('A synchronous event hook returned a Future.');
      }
    });
    // Copy on registration so the hot publication path borrows a stable list.
    _hooks = [..._hooks, hook];
    registration = EventHook._(() {
      hook.active = false;
      _hooks = [..._hooks]..remove(hook);
    });
    return registration;
  }

  /// Lends a publication-only capability restricted to values of type [T].
  EventPublisher<T> publisher<T extends E>() => _Publisher<T>(publish);

  /// Invokes matching hooks in registration order. A disposed source ignores
  /// late publications from borrowed producers.
  @override
  void publish(E event) {
    if (_hooks.isEmpty) return;
    if (_publishing) {
      _diagnose(StateError('Recursive event publication.'), StackTrace.current);
      return;
    }
    _publishing = true;
    try {
      for (final hook in _hooks) {
        if (!hook.active) continue;
        try {
          hook.receive(event);
        } catch (error, stack) {
          _diagnose(error, stack);
        }
      }
    } finally {
      _publishing = false;
    }
  }

  bool _diagnosing = false;
  void _diagnose(Object error, StackTrace stack) {
    if (_diagnosing) return;
    _diagnosing = true;
    try {
      on_failure(error, stack);
    } catch (_) {
      // Diagnostics cannot change the producer's decision.
    } finally {
      _diagnosing = false;
    }
  }

  /// Detaches all registrations and permanently closes admission.
  void dispose() {
    _closed = true;
    for (final hook in _hooks) {
      hook.active = false;
    }
    _hooks = const [];
  }
}

final class _Hook<E> {
  _Hook(this.receive);
  final void Function(E) receive;
  bool active = true;
}

final class _Publisher<E extends Object> implements EventPublisher<E> {
  _Publisher(this._publish);
  final void Function(E) _publish;
  @override
  void publish(E event) => _publish(event);
}
