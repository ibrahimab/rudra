part of '../rudra_events.dart';

/// Serializes a logical consumer's registrations, even across registries.
/// Separate sequences never wait for each other's callback futures.
///
/// ```dart
/// final order = EventSequence();
/// events.subscribe<int>(print, sequence: order);
/// events.subscribe<String>(print, sequence: order);
/// await order.drain();
/// ```
final class EventSequence {
  /// Creates an empty sequence. No timer is started until work arrives.
  EventSequence();

  // Bound consecutive synchronous calls and chains of already-ready futures.
  // Time checks are amortized. One callback cannot be preempted by Dart.
  static const _batch_size = 1024;
  static const _clock_stride = 16;
  static const _slice_us = 2000;
  final _queue = Queue<_Work>();
  bool _scheduled = false;
  _Run? _running;

  /// Adds a consumer-owned [action] at this boundary. Runs after earlier
  /// deliveries and before later ones. Errors propagate through the returned
  /// future. Never await this from a callback on the same sequence.
  Future<void> schedule(FutureOr<void> Function() action) {
    final marker = _Marker(action);
    _add(marker);
    return marker.done.future;
  }

  /// Waits for the accepted prefix across all participating registrations.
  Future<void> drain() => _queue.isEmpty ? Future.value() : schedule(() {});

  void _add(_Work work) {
    // Switching channels, or registering twice on this sequence, ends the
    // previous run. A subsequent publication cannot extend it past this one.
    if (_queue.isNotEmpty) _queue.last.seal();
    if (!_scheduled) {
      Timer.run(_process);
      _scheduled = true;
    }
    _queue.addLast(work);
  }

  Future<void> _process() async {
    final clock = Stopwatch()..start();
    var delivered = 0;
    var check_at = _clock_stride;
    while (_queue.isNotEmpty) {
      final work = _queue.first;
      work.seal();
      if (work is _Run) {
        _running = work;
        final before = work.index;
        try {
          final result = work.invoke(check_at - delivered);
          if (result is Future<void>) await result;
        } catch (error, stack) {
          work.handle._owner._diagnose(error, stack);
        } finally {
          _running = null;
        }
        delivered += work.index - before;
        if (work.remaining == 0) {
          _queue.removeFirst();
          work.finish();
        }
      } else if (work is _Marker) {
        try {
          final result = work.action();
          if (result is Future<void>) await result;
          work.done.complete();
        } catch (error, stack) {
          work.done.completeError(error, stack);
        }
        _queue.removeFirst();
        delivered++;
      }
      if (delivered >= check_at) {
        if (delivered >= _batch_size ||
            clock.elapsedMicroseconds >= _slice_us) {
          break;
        }
        check_at = delivered + _clock_stride;
      }
    }
    if (_queue.isEmpty) {
      _scheduled = false;
    } else {
      try {
        Timer.run(_process);
      } catch (error, stack) {
        // Preserve accepted work if a custom zone rejects rescheduling.
        final first = _queue.first;
        if (first is _Run) first.handle._owner._diagnose(error, stack);
        scheduleMicrotask(_process);
      }
    }
  }

  int _discard(EventSubscription handle) {
    var count = 0;
    final running = _running;
    final current = running?.handle == handle ? running : null;
    _queue.removeWhere((work) {
      if (work is! _Run || work.handle != handle) return false;
      count += work.remaining;
      work.cancelled = true;
      if (work == current) return false;
      // A prefix that included an in-flight call must still wait for it.
      work.fence?.complete(current?.barrier());
      return true;
    });
    handle._last = current;
    return count;
  }
}

/// One growing prefix shared by matching listeners. Sealing disconnects the
/// publisher so the last reader releases the payload, even on a quiet channel.
final class _Segment<T extends Object> {
  _Segment(this._channel, T first) : values = [first];

  // A growable list expands to 2^n - 1 slots on the VM. Short runs (e.g.
  // alternating types) only pay for their actual list growth.
  static const capacity = 1023;
  final List<T> values;
  _Channel<T>? _channel;

  void seal() {
    _channel?._open = null;
    _channel = null;
  }
}

sealed class _Work {
  void seal();
}

final class _Run<T extends Object> implements _Work {
  _Run(this.segment, this.listener);
  final _Segment<T> segment;
  final _Listener<T> listener;
  int index = 0;
  bool cancelled = false;
  Completer<void>? fence;

  EventSubscription get handle => listener.subscription;
  int get remaining => cancelled ? 0 : segment.values.length - index;

  @override
  void seal() => segment.seal();

  // Keep the typed callback and list in locals for the synchronous fast
  // path. Advance before invoking so a throw or self-discard never retries.
  FutureOr<void> invoke(int budget) {
    final values = segment.values;
    if (listener.batch case final batch?) {
      // The publisher was disconnected before invocation. No other reader
      // can mutate this segment or see these values change during an await.
      index = values.length;
      return batch(UnmodifiableListView(values));
    }
    final receive = listener.receive!;
    final end = index + budget;
    while (!cancelled && index < values.length && index < end) {
      final completion = receive(values[index++]);
      if (completion is Future<void>) return completion;
    }
  }

  Future<void> barrier() {
    seal();
    return (fence ??= Completer<void>()).future;
  }

  void finish() {
    fence?.complete();
    if (handle._last == this) {
      handle._last = null;
      handle._settle();
    }
  }
}

final class _Marker implements _Work {
  _Marker(this.action);
  final FutureOr<void> Function() action;
  final done = Completer<void>();

  @override
  void seal() {}
}
