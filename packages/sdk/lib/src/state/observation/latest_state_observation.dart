import 'latest_state_subscription.dart';

/// Owns authoritative observation of an independently established value.
///
/// Each subscriber receives the latest available value and subsequent
/// updates. Intermediate undelivered values may coalesce.
///
/// Explicit closure and authoritative invalidation terminate observation.
/// Neither operation manufactures a replacement domain value.
///
/// Example:
/// ```dart
/// final observation = LatestStateObservation<int>(0);
///
/// observation.publish(10);
///
/// print(await observation.observe().first); // prints: 10
///
/// await observation.close();
/// ```
final class LatestStateObservation<T extends Object> {
  /// Establishes an observation domain with [initial].
  ///
  /// Construction creates no external resources or active subscriptions.
  LatestStateObservation(T initial) : _current = initial;

  /// Latest established authoritative value.
  T _current;

  /// Independently owned observation registrations.
  final Set<LatestStateSubscription<T>> _subscriptions = {};

  /// First authoritative observation failure.
  Object? _failure;

  /// Original stack trace of the retained observation failure.
  StackTrace? _failure_stack;

  /// Whether explicit closure has begun.
  bool _closed = false;

  /// Retained asynchronous closure operation.
  Future<void>? _closing;

  /// Whether authoritative observation remains available.
  bool get is_available => !_closed && _failure == null;

  /// Returns the latest established value.
  ///
  /// Throws when authoritative observation is unavailable.
  T get current {
    require_available();

    return _current;
  }

  /// Creates an independent observation stream.
  ///
  /// Observation starts only when the returned stream is subscribed to.
  /// Each subscription begins with the latest established value.
  Stream<T> observe() {
    return LatestStateSubscription<T>(attach: _attach, detach: _detach).stream;
  }

  /// Publishes an authoritative [value].
  ///
  /// Retains the value before offering it to subscribers.
  /// Throws when the observation domain is unavailable.
  void publish(T value) {
    require_available();

    _current = value;

    for (final subscription in _subscriptions) {
      subscription.offer(value);
    }
  }

  /// Invalidates authoritative observation using [error] and [stack_trace].
  ///
  /// Retains the first failure and terminates existing subscribers.
  /// Subsequent observation attempts receive the same original failure.
  void invalidate(Object error, StackTrace stack_trace) {
    if (!is_available) {
      return;
    }

    _failure = error;
    _failure_stack = stack_trace;

    // Subscriber termination may release registrations. Iterate over
    // a stable collection rather than the mutable ownership set.
    for (final subscription in _subscriptions.toList()) {
      subscription.end(error, stack_trace).ignore();
    }
  }

  /// Requires the observation domain to remain authoritative.
  ///
  /// Throws [StateError] after explicit closure, or propagates the
  /// retained authoritative failure with its original stack trace.
  void require_available() {
    if (_closed) {
      throw StateError('Latest-state observation is closed.');
    }

    final failure = _failure;

    if (failure != null) {
      Error.throwWithStackTrace(failure, _failure_stack!);
    }
  }

  /// Releases the observation domain and drains owned subscriptions.
  ///
  /// Explicit closure does not manufacture a terminal domain value.
  /// Paused consumers must resume or cancel for closure to settle.
  ///
  /// Repeated calls return the retained closure operation.
  Future<void> close() {
    return _closing ??= _close();
  }

  /// Registers [subscription] against the current authoritative lifecycle.
  void _attach(LatestStateSubscription<T> subscription) {
    final failure = _failure;

    // Failed domains must preserve failure evidence rather than
    // presenting their last retained value as currently authoritative.
    if (failure != null) {
      subscription.end(failure, _failure_stack).ignore();

      return;
    }

    if (_closed) {
      subscription.end().ignore();

      return;
    }

    _subscriptions.add(subscription);

    subscription.offer(_current);
  }

  /// Releases the registration belonging to [subscription].
  void _detach(LatestStateSubscription<T> subscription) {
    _subscriptions.remove(subscription);
  }

  /// Prohibits publication and drains all owned observation resources.
  Future<void> _close() async {
    _closed = true;

    await Future.wait<void>([
      for (final subscription in _subscriptions.toList()) subscription.end(),
    ]);

    _subscriptions.clear();
  }
}
