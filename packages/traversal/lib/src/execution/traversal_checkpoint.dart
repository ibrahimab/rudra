import 'traversal_cancellation.dart';

/// Internal control signal indicating cooperative cancellation.
///
/// This exception is consumed by the traversal execution.
/// It is not a filesystem inspection failure.
///
/// A checkpoint raises this internal signal. The traversal owner releases
/// native resources before returning a cancelled result.
///
/// `cancellation` is the execution's TraversalCancellation. A checkpoint
/// surfaces the requested cancellation before the next operation.
///
/// Example:
/// ```dart
/// final cancellation = TraversalCancellation()..request();
/// final checkpoint = TraversalCheckpoint(
///   cancellation: cancellation,
///   yield_interval: 32,
/// );
/// await checkpoint.check(); // throws: TraversalCancelled
/// ```
final class TraversalCancelled implements Exception {
  /// Creates the internal cancellation control signal.
  const TraversalCancelled();
}

/// Coordinates cancellation checkpoints and event-loop yielding.
///
/// Native synchronous operations cannot necessarily be
/// interrupted. Checkpoints allow cancellation to be observed
/// between those operations.
///
/// Example:
/// ```dart
/// final cancellation = TraversalCancellation();
///
/// final checkpoint = TraversalCheckpoint(
///   cancellation: cancellation,
///   yield_interval: 32,
/// );
///
/// await checkpoint.check();
/// ```
final class TraversalCheckpoint {
  /// Creates an operation-local checkpoint coordinator.
  ///
  /// [cancellation] supplies the cooperative cancellation signal.
  /// [yield_interval] must be positive.
  TraversalCheckpoint({
    required this.cancellation,
    required this.yield_interval,
  }) {
    if (yield_interval < 1) {
      throw ArgumentError('Invalid checkpoint yield interval.');
    }
  }

  /// Cancellation signal borrowed from the execution caller.
  final TraversalCancellation cancellation;

  /// Maximum checkpoints between event-loop yields.
  final int yield_interval;

  /// Number of checkpoints since the previous event-loop yield.
  int _checkpoints = 0;

  /// Checks cancellation and periodically yields to the event loop.
  ///
  /// Throws [TraversalCancelled] when cancellation is observed.
  Future<void> check() async {
    _require_active();

    _checkpoints++;

    if (_checkpoints >= yield_interval) {
      _checkpoints = 0;

      // A microtask-only loop can starve timer and IPC events.
      // Yielding through the event queue permits cancellation
      // requests to become observable.
      await Future<void>.delayed(Duration.zero);

      _require_active();
    }
  }

  /// Rejects continued execution after cancellation is requested.
  void _require_active() {
    if (cancellation.is_requested) {
      throw const TraversalCancelled();
    }
  }
}
