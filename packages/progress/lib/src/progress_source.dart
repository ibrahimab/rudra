import 'dart:async';

import 'package:rudra_events/rudra_events.dart';
import 'package:rudra_events/rudra_state.dart';

import 'execution/execution_progress.dart';
import 'progress_state.dart';
import 'sampling/execution_progress_snapshot.dart';

/// Owns an independently observable execution progress domain.
///
/// Retains one active or terminal execution. A retained terminal execution
/// must be explicitly retired before another execution can begin.
///
/// This is a transient retention policy, not production scan admission.
///
/// Observation delivery, measurement, sampling and publication scheduling
/// are delegated to independently owned capabilities.
///
/// Example:
/// ```dart
/// final source = ProgressSource(monotonic_now: () => Duration.zero);
/// try {
///   final execution = source.begin(); // returns: ExecutionProgress
///   await execution.finish(ExecutionProgressStatus.completed);
///
///   final state = await source.observe().first; // returns: ProgressState
///   print(state.execution!.status.name); // prints: completed
///
///   source.retire();
///   assert(source.current.execution == null);
/// } finally {
///   await source.close();
/// }
/// ```
///
/// A possible sequence for an attached reader is
///
/// ```text
/// source            reader                 execution
/// empty      -----> latest state
/// begin      -----> active                consume observations
/// timer      -----> sampled active       consume more observations
/// finish     -----> retained terminal
/// retire     -----> empty
/// close      -----> stream done
/// ```
///
/// Delivery may coalesce adjacent states. A late reader still receives the
/// latest retained state while the source remains available.
final class ProgressSource {
  /// Creates an established, initially empty progress domain.
  ///
  /// [events] receives each immutable sample at its publication boundary.
  /// [snapshot_interval] controls ordinary active snapshot publication.
  /// [monotonic_now] optionally supplies deterministic monotonic timing.
  /// [periodic_timer] optionally supplies deterministic timer construction.
  ///
  /// Throws [ArgumentError] for a nonpositive snapshot interval.
  /// Construction starts no timers or external operations.
  ProgressSource({
    this.snapshot_interval = default_snapshot_interval,
    this.events,
    Duration Function()? monotonic_now,
    Timer Function(Duration, void Function(Timer))? periodic_timer,
  }) : _monotonic_now = monotonic_now,
       _periodic_timer = periodic_timer {
    if (snapshot_interval <= Duration.zero) {
      throw ArgumentError.value(
        snapshot_interval,
        'snapshot_interval',
        'Snapshot interval must be positive.',
      );
    }
  }

  /// Optional borrowed publication tap for original immutable samples.
  final EventPublisher<ExecutionProgressSnapshot>? events;

  /// Default publication interval, producing four active snapshots per second.
  static const default_snapshot_interval = Duration(milliseconds: 250);

  /// Positive interval between ordinary active snapshots. Defaults to 250 ms. A
  /// smaller interval requests more captures without changing measurement
  /// frequency. Startup and terminal capture bypass this interval.
  final Duration snapshot_interval;

  /// Optional borrowed monotonic timing capability.
  final Duration Function()? _monotonic_now;

  /// Optional borrowed timer construction capability.
  final Timer Function(Duration, void Function(Timer))? _periodic_timer;

  /// Owned authoritative latest-value observation domain.
  final LatestStateObservation<ProgressState> _observation =
      LatestStateObservation(const ProgressState(execution: null));

  /// Current or retained execution owned by this domain.
  OwnedExecutionProgress? _execution;

  /// Last allocated source-local execution identifier.
  int _last_execution_id = 0;

  /// Whether this slice can currently contribute to a composite snapshot.
  bool get is_available => _observation.is_available;

  /// Returns the latest established immutable domain state.
  ///
  /// Throws when authoritative observation is unavailable.
  ProgressState get current => _observation.current;

  /// Creates a single-subscription stream with the latest retained value.
  ///
  /// An attached subscriber may skip intermediate values when successive
  /// publications race delivery or the subscription is paused. Retained
  /// terminal outcomes remain available until [retire] or [close]. Callers
  /// cancel their subscriptions before closing the source to avoid waiting on
  /// a paused consumer. An authoritative failure ends observation with the
  /// retained error and stack trace.
  Stream<ProgressState> observe() => _observation.observe();

  /// Starts a new source-owned execution and captures initial activity.
  ///
  /// Returns a borrowed capability for measurement and terminal outcome.
  /// A retained execution, active or terminal, causes [StateError]. A closed
  /// source also throws [StateError]. A previously invalidated source rethrows
  /// its retained failure. If startup capture or timer setup fails, the
  /// failure invalidates observation and propagates to the caller.
  ///
  /// Supply [observations] for ordered entry and issue delivery. Await
  /// execution.finish before reading terminal measurements or closing.
  ExecutionProgress begin({EventRegistry? observations}) {
    _observation.require_available();

    _require_empty();

    final execution = _create_execution();

    // Establish ownership before starting publication. Initial capture
    // can fail synchronously and must invalidate the owned execution.
    _execution = execution;

    try {
      execution.start();
      if (observations != null) execution.attach(observations);

      return execution;
    } catch (error, stack_trace) {
      _invalidate(error, stack_trace);

      rethrow;
    }
  }

  /// Retires a retained terminal execution.
  ///
  /// Publishes an established empty domain without ending observation.
  /// Throws [StateError] while active or still finishing. Await finish first.
  void retire() {
    _observation.require_available();

    final execution = _execution;

    if (execution == null) {
      return;
    }

    // An active execution still owns measurement and publication
    // resources. Retiring it would silently revoke an unfinished operation.
    if (execution.is_active || execution.is_settling) {
      throw StateError('Cannot retire an active progress execution.');
    }

    execution.revoke();

    _execution = null;

    _observation.publish(const ProgressState(execution: null));
  }

  /// Revokes retained execution access and closes authoritative observation.
  ///
  /// Does not manufacture an execution outcome.
  /// Consumers should cancel their observation subscriptions first.
  ///
  /// Repeated calls retain the observation domain's closure operation.
  Future<void> close() {
    _execution?.revoke();

    _execution = null;

    return _observation.close();
  }

  /// Requires that no previous execution remains retained.
  void _require_empty() {
    if (_execution != null) {
      throw StateError('A progress execution remains retained.');
    }
  }

  /// Composes an independently owned execution progress lifecycle.
  ///
  /// The new execution receives only its required callbacks and timing
  /// capabilities, rather than access to this source's private state.
  OwnedExecutionProgress _create_execution() {
    return OwnedExecutionProgress(
      execution_id: ++_last_execution_id,
      snapshot_interval: snapshot_interval,
      publish: _publish,
      on_failure: _invalidate,
      monotonic_now: _monotonic_now,
      periodic_timer: _periodic_timer,
    );
  }

  /// Publishes [snapshot] as the established progress domain value.
  void _publish(ExecutionProgressSnapshot snapshot) {
    _observation.publish(ProgressState(execution: snapshot));
    events?.publish(snapshot);
  }

  /// Invalidates authoritative observation using [error] and [stack_trace].
  ///
  /// Stops further publication without changing the execution outcome.
  void _invalidate(Object error, StackTrace stack_trace) {
    _execution?.stop_publication();

    _observation.invalidate(error, stack_trace);
  }
}
