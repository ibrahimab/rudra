import 'dart:async';

import '../execution/execution_telemetry_status.dart';
import '../sampling/execution_telemetry_snapshot.dart';

/// Schedules execution telemetry snapshot capture and publication.
///
/// Publishes initial and terminal snapshots immediately. Ordinary active
/// snapshots follow a separately configured periodic cadence.
///
/// Sampling and publication failures terminate this publication lifecycle
/// and are reported to the authoritative domain owner.
///
/// Example:
/// ```dart
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// Future<void> main() async {
///   final source = TelemetrySource(); // returns: TelemetrySource
///   final execution = source.begin(); // returns: OwnedExecutionTelemetry
///
///   execution.finish(ExecutionTelemetryStatus.completed);
///
///   await source.close();
/// }
/// ```
///
/// TelemetrySource composes the internal publisher for each execution.
final class TelemetrySnapshotPublisher {
  /// Creates an inactive snapshot publication lifecycle.
  ///
  /// [interval] controls active publication cadence.
  /// [capture] creates measurements for an established execution status.
  /// [publish] accepts captured immutable snapshots.
  /// [on_failure] reports authoritative snapshot production failure.
  /// [periodic_timer] optionally supplies deterministic timer construction.
  ///
  /// Throws [ArgumentError] for a nonpositive interval.
  TelemetrySnapshotPublisher({
    required this.interval,
    required ExecutionTelemetrySnapshot Function(ExecutionTelemetryStatus)
    capture,
    required void Function(ExecutionTelemetrySnapshot) publish,
    required void Function(Object, StackTrace) on_failure,
    Timer Function(Duration, void Function(Timer))? periodic_timer,
  }) : _capture = capture,
       _publish = publish,
       _on_failure = on_failure,
       _periodic_timer = periodic_timer ?? Timer.periodic {
    if (interval <= Duration.zero) {
      throw ArgumentError.value(interval, 'interval');
    }
  }

  /// Interval between ordinary active publications.
  final Duration interval;

  /// Borrowed snapshot production capability.
  final ExecutionTelemetrySnapshot Function(ExecutionTelemetryStatus) _capture;

  /// Authoritative snapshot acceptance callback.
  final void Function(ExecutionTelemetrySnapshot) _publish;

  /// Authoritative failure notification callback.
  final void Function(Object, StackTrace) _on_failure;

  /// Timer construction capability.
  final Timer Function(Duration, void Function(Timer)) _periodic_timer;

  /// Owned periodic publication timer.
  Timer? _timer;

  /// Whether the publication lifecycle has started.
  bool _started = false;

  /// Whether further publication has been prohibited.
  bool _stopped = false;

  /// Publishes initial activity and begins periodic capture.
  ///
  /// Startup failures invalidate publication and propagate to the owner.
  /// Throws [StateError] after previous startup or termination.
  void start() {
    if (_started || _stopped) {
      throw StateError('Telemetry publication cannot be started.');
    }

    _started = true;

    try {
      // Initial activity is established immediately, rather than waiting
      // for the first ordinary periodic publication.
      _capture_and_publish(ExecutionTelemetryStatus.active);

      _timer = _periodic_timer(interval, (_) => _publish_active());
    } catch (error, stack_trace) {
      _fail(error, stack_trace);

      rethrow;
    }
  }

  /// Publishes final measurements for terminal [status].
  ///
  /// Stops periodic capture before publishing the terminal snapshot.
  /// If publication was previously invalidated, no new snapshot is
  /// manufactured; execution outcome remains the owner's responsibility.
  ///
  /// Throws [ArgumentError] for a nonterminal status.
  void finish(ExecutionTelemetryStatus status) {
    if (!status.is_terminal) {
      throw ArgumentError.value(status, 'status');
    }

    if (_stopped) {
      return;
    }

    // Stop ordinary publication first so a delayed timer callback
    // cannot overwrite the terminal outcome with an active snapshot.
    stop();

    try {
      _capture_and_publish(status);
    } catch (error, stack_trace) {
      _on_failure(error, stack_trace);
    }
  }

  /// Stops periodic publication without creating a terminal snapshot.
  ///
  /// Repeated calls have no additional effect.
  void stop() {
    _stopped = true;

    _timer?.cancel();
    _timer = null;
  }

  /// Captures and publishes one ordinary active snapshot.
  void _publish_active() {
    // A callback already admitted by the timer must not publish after
    // cancellation or terminal publication.
    if (_stopped) {
      return;
    }

    try {
      _capture_and_publish(ExecutionTelemetryStatus.active);
    } catch (error, stack_trace) {
      _fail(error, stack_trace);
    }
  }

  /// Captures one snapshot for [status] and forwards it to the owner.
  void _capture_and_publish(ExecutionTelemetryStatus status) {
    _publish(_capture(status));
  }

  /// Stops publication and forwards [error] with its [stack_trace].
  void _fail(Object error, StackTrace stack_trace) {
    stop();

    _on_failure(error, stack_trace);
  }
}
