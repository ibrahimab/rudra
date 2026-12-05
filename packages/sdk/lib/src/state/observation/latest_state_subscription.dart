import 'dart:async';

/// Owns one independently coalesced latest-value observation subscription.
///
/// The subscription retains at most one undelivered value. Pausing a
/// subscription does not cause intermediate values to accumulate.
///
/// Delivery occurs outside the publisher's synchronous call stack.
///
/// Example:
/// ```dart
/// import 'package:rudra_sdk/src/state/observation/latest_state_subscription.dart';
///
/// Future<void> main() async {
///   final subscription = LatestStateSubscription<int>(
///     attach: (listener) => listener.offer(10),
///     detach: (_) {},
///   ); // returns: LatestStateSubscription<int>
///
///   print(await subscription.stream.first); // prints: 10
/// }
/// ```
final class LatestStateSubscription<T extends Object> {
  /// Creates a subscription with explicit ownership callbacks.
  ///
  /// [attach] registers the subscription when observation begins.
  /// [detach] releases the registration when observation ends.
  /// Construction does not begin observation.
  LatestStateSubscription({
    required void Function(LatestStateSubscription<T>) attach,
    required void Function(LatestStateSubscription<T>) detach,
  }) : _detach = detach {
    _controller = StreamController<T>(
      sync: true,
      onListen: () => attach(this),
      onResume: _schedule,
      onCancel: _cancel,
    );
  }

  /// Callback releasing the owner's subscription registration.
  final void Function(LatestStateSubscription<T>) _detach;

  /// Owned single-subscription stream controller.
  late final StreamController<T> _controller;

  /// Latest value awaiting delivery, if any.
  T? _pending;

  /// Whether a delivery microtask already holds the scheduling reservation.
  bool _scheduled = false;

  /// Whether the subscription rejects further publication.
  bool _stopped = false;

  /// Whether the consumer has cancelled observation.
  bool _cancelled = false;

  /// Retained stream termination operation.
  Future<void>? _ending;

  /// Independently owned observation stream.
  Stream<T> get stream => _controller.stream;

  /// Offers [value] as the latest authoritative observation.
  ///
  /// Replaces any undelivered value. Does not invoke consumer callbacks
  /// synchronously or admit values after termination.
  void offer(T value) {
    if (_stopped) {
      return;
    }

    // Only the latest state matters. Retaining older pending values
    // would allow slow consumers to accumulate unbounded history.
    _pending = value;

    _schedule();
  }

  /// Stops accepting values and releases the pending slot immediately.
  ///
  /// [error] is delivered before the done event unless the consumer cancels.
  /// [stack_trace] carries the authoritative failure's original stack trace.
  ///
  /// The first call chooses the terminal notification. Repeated calls return
  /// the same future. Awaiting termination requires a listener that consumes
  /// done or cancels. In particular, ending an unlistened stream can leave the
  /// future pending until a subscription is attached.
  Future<void> end([Object? error, StackTrace? stack_trace]) {
    _stopped = true;
    _pending = null;

    // Termination is deferred to avoid closing a synchronous controller
    // while it is still delivering an observation.
    return _ending ??= Future<void>.microtask(
      () => _terminate_stream(error, stack_trace),
    );
  }

  /// Determines whether another delivery operation may be admitted.
  ///
  /// Scheduling is prohibited after termination, while another delivery
  /// is reserved, while paused, or when no value awaits delivery.
  bool _can_schedule() {
    return !_stopped &&
        !_scheduled &&
        !_controller.isPaused &&
        _pending != null;
  }

  /// Schedules at most one asynchronous delivery operation.
  void _schedule() {
    if (!_can_schedule()) {
      return;
    }

    // Reserve delivery before scheduling it so further offers cannot
    // enqueue additional microtasks for the same subscription.
    _scheduled = true;

    scheduleMicrotask(_deliver_latest);
  }

  /// Delivers the most recent pending value.
  ///
  /// Rechecks lifecycle state because pause, cancellation or termination
  /// may have occurred after the delivery operation was scheduled.
  void _deliver_latest() {
    _scheduled = false;

    if (!_can_schedule()) {
      return;
    }

    final value = _pending!;

    // Release the pending slot before calling consumer code. Any
    // subsequent publication can then occupy a fresh pending slot.
    _pending = null;

    _controller.add(value);
  }

  /// Delivers an optional terminal error and closes the stream.
  ///
  /// [error] and [stack_trace] carry authoritative failure evidence.
  /// Consumer cancellation takes precedence over error delivery.
  Future<void> _terminate_stream(Object? error, StackTrace? stack_trace) async {
    if (!_cancelled && error != null) {
      _controller.addError(error, stack_trace);
    }

    await _controller.close();
  }

  /// Prohibits further delivery and releases the owner's registration.
  void _cancel() {
    _cancelled = true;
    _stopped = true;
    _pending = null;

    _detach(this);
  }
}
