part of '../rudra_events.dart';

/// Lost deliveries for a single registration. Callback errors are separate.
final class EventLoss implements Exception {
  EventLoss._(this.count, this.cause);

  /// Number of affected values for this registration.
  final int count;

  /// Admission error, or null for explicit discard.
  final Object? cause;

  @override
  String toString() => 'Lost $count deliveries (${cause ?? "discarded"}).';
}

/// One registration. Cancellation never waits, including inside a callback.
/// Await [done] only from outside this sequence.
final class EventSubscription {
  EventSubscription._(this._owner, this._sequence, this._remove, this._on_loss);

  final EventRegistry _owner;
  final EventSequence _sequence;
  final FutureOr<void> Function(EventLoss)? _on_loss;
  void Function(EventSubscription)? _remove;
  final _done = Completer<void>();
  _Run? _last;
  int _lost = 0;
  int _notifications = 0;

  /// Whether new publications still reach this registration.
  bool get is_active => _remove != null;

  /// Total rejected or explicitly discarded deliveries.
  int get lost => _lost;

  /// Settles after retirement, queued work and any running callback.
  Future<void> get done => _done.future;

  /// Captures the current prefix without stopping admission.
  Future<void> drain() => _last?.barrier() ?? Future<void>.value();

  /// Stops admission immediately, preserving accepted work. Safe to repeat.
  void cancel() {
    final remove = _remove;
    _remove = null;
    remove?.call(this);
    _settle();
  }

  /// Cancels and removes pending work. Returns the newly discarded count.
  /// The current callback can finish normally, including self-cancellation.
  int discard() {
    cancel();
    final count = _sequence._discard(this);
    if (count > 0) _loss(count, null, StackTrace.current);
    _settle();
    return count;
  }

  void _accept(_Run run) {
    _sequence._add(run);
    _last = run;
  }

  void _settle() {
    if (is_active ||
        _last != null ||
        _notifications != 0 ||
        _done.isCompleted) {
      return;
    }
    _owner._owned.remove(this);
    _done.complete();
    _owner._check_done();
  }

  void _loss(int count, Object? cause, StackTrace stack) {
    _lost += count;
    _owner._lost += count;
    _notifications++;
    // Never invoke a diagnostic adapter in the producer's call stack.
    scheduleMicrotask(() {
      final failure = EventLoss._(count, cause);
      try {
        final result = _on_loss?.call(failure);
        if (result is Future<void>) result.ignore();
      } catch (error, trace) {
        _owner._diagnose(error, trace);
      } finally {
        _owner._diagnose(failure, stack);
        _notifications--;
        _settle();
      }
    });
  }
}
