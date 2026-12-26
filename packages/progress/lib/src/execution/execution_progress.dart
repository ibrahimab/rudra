import 'dart:async';

import 'package:rudra_events/rudra_events.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_target_contracts/rudra_target_observation.dart';

import '../measurement/progress_accumulator.dart';
import '../publication/progress_snapshot_publisher.dart';
import '../sampling/execution_progress_snapshot.dart';
import '../sampling/progress_snapshot_sampler.dart';
import 'execution_progress_status.dart';

/// Borrowed execution-local progress capability.
///
/// The authoritative source owns construction and resource revocation.
/// The execution owner consumes observations and establishes the outcome.
///
/// Example:
/// ```dart
/// final source = ProgressSource();
/// final execution = source.begin(); // returns: ExecutionProgress
///
/// assert(execution.is_active);
///
/// execution.finish(ExecutionProgressStatus.completed);
///
/// assert(!execution.is_active);
///
/// await source.close();
/// ```
sealed class ExecutionProgress {
  /// Source-local execution identifier.
  int get execution_id;

  /// Whether a terminal execution outcome has not yet been established.
  bool get is_active;

  /// Consumes [observation] and updates execution-local measurements.
  ///
  /// Throws [StateError] after terminal outcome or ownership revocation.
  void consume(FilesystemObservation observation);

  /// Establishes the terminal execution [status].
  ///
  /// Throws [ArgumentError] for an active status.
  /// Throws [StateError] after terminal outcome or ownership revocation.
  /// Returns when accepted measurements and terminal publication settle.
  /// The clock stops at this call, independently of time spent draining.
  Future<void> finish(ExecutionProgressStatus status);
}

/// Internal owned implementation of the execution progress capability.
///
/// Composes measurement, sampling and publication without inspecting the
/// owning source's implementation state.
///
/// This type is not exported through the public SDK library.
///
/// ProgressSource creates the execution, starts capture, and lends its
/// measurement capability. Retiring a terminal execution revokes that
/// capability and publishes an empty domain.
///
/// Only the progress owner drives publication and revocation. This fixture
/// captures an execution that finishes before observing any entries.
///
/// Example:
/// ```dart
/// final snapshots = <ExecutionProgressSnapshot>[];
/// final execution = OwnedExecutionProgress(
///   execution_id: 1,
///   snapshot_interval: const Duration(milliseconds: 250),
///   publish: snapshots.add,
///   on_failure: Error.throwWithStackTrace,
/// );
/// try {
///   execution.start();
///   execution.finish(ExecutionProgressStatus.completed);
///   assert(snapshots.last.status == ExecutionProgressStatus.completed);
/// } finally {
///   execution.revoke();
/// }
/// ```
final class OwnedExecutionProgress extends ExecutionProgress {
  /// Creates an execution owned by an authoritative progress source.
  ///
  /// [execution_id] identifies the execution within its source.
  /// [snapshot_interval] controls ordinary active publication.
  /// [publish] accepts immutable execution snapshots.
  /// [on_failure] reports authoritative observation failure.
  /// [monotonic_now] optionally supplies deterministic monotonic timing.
  /// [periodic_timer] optionally supplies deterministic timer construction.
  ///
  /// Construction does not begin sampling or publication.
  OwnedExecutionProgress({
    required this.execution_id,
    required Duration snapshot_interval,
    required void Function(ExecutionProgressSnapshot) publish,
    required void Function(Object, StackTrace) on_failure,
    Duration Function()? monotonic_now,
    Timer Function(Duration, void Function(Timer))? periodic_timer,
  }) : _on_failure = on_failure {
    _sampler = ProgressSnapshotSampler(
      execution_id: execution_id,
      accumulator: _accumulator,
      monotonic_now: monotonic_now,
    );

    _publisher = ProgressSnapshotPublisher(
      interval: snapshot_interval,
      capture: (status) => _sampler.capture(status, at: _sample_at),
      publish: publish,
      on_failure: on_failure,
      periodic_timer: (interval, tick) =>
          (periodic_timer ?? Timer.periodic)(interval, (timer) {
            if (!is_active || _revoked) return;
            final sequence = _sequence;
            if (sequence == null) {
              tick(timer);
            } else {
              // The marker separates measurements on either side of the tick.
              _schedule(sequence, () => tick(timer)).ignore();
            }
          }),
    );
  }

  /// Positive identifier allocated by the retaining source for this execution.
  @override
  final int execution_id;

  /// Owned measurement accumulator.
  final ProgressAccumulator _accumulator = ProgressAccumulator();

  /// Owned monotonic snapshot sampler.
  late final ProgressSnapshotSampler _sampler;

  /// Owned snapshot publication lifecycle.
  late final ProgressSnapshotPublisher<ExecutionProgressSnapshot> _publisher;

  /// Established execution activity or terminal outcome.
  ExecutionProgressStatus _status = ExecutionProgressStatus.active;

  /// Whether the owning source has started this execution.
  bool _started = false;

  /// Whether the owning source has revoked execution access.
  bool _revoked = false;

  /// Whether no terminal outcome has been established. A revoked execution may
  /// still report active when closed without an outcome.
  @override
  bool get is_active => _status == ExecutionProgressStatus.active;

  /// Initializes sampling and immediate active publication.
  ///
  /// Must be called only by the owning source.
  /// Initialization failures propagate to that owner.
  void start() {
    if (_started || _revoked) {
      throw StateError('Progress execution cannot be started.');
    }

    _started = true;

    // Establish the timing baseline before the publisher requests
    // the initial active snapshot.
    _sampler.start();

    _publisher.start();
  }

  final void Function(Object, StackTrace) _on_failure;
  EventSequence? _sequence;
  Duration? _sample_at;
  bool _settling = false;

  /// Whether this execution still owns a terminal sample in flight.
  bool get is_settling => _settling;

  Future<void> _schedule(EventSequence sequence, void Function() sample) {
    try {
      final at = _sampler.timestamp();
      return sequence
          .schedule(() {
            _sample_at = at;
            sample();
          })
          .catchError(_on_failure);
    } catch (error, stack) {
      _on_failure(error, stack);
      return Future.value();
    }
  }

  EventSubscription? _entries;
  EventSubscription? _issues;

  /// Binds a running execution to [events] until finish or revocation.
  void attach(EventRegistry events) {
    _require_active();
    final sequence = _sequence = EventSequence();
    void lost(EventLoss loss) => _on_failure(loss, StackTrace.current);
    _entries = events.subscribe<FilesystemEntry>(
      _measure(_accumulator.consume_entry),
      sequence: sequence,
      on_loss: lost,
    );
    _issues = events.subscribe<InspectionIssue>(
      _measure(_accumulator.consume_issue),
      sequence: sequence,
      on_loss: lost,
    );
  }

  // A rejected counter update must invalidate this slice rather than present
  // a silently short count. The required operation can still finish.
  void Function(T) _measure<T>(void Function(T) consume) {
    return (value) {
      try {
        consume(value);
      } catch (error, stack) {
        _detach();
        _on_failure(error, stack);
        rethrow;
      }
    };
  }

  void _detach() {
    _entries?.cancel();
    _issues?.cancel();
  }

  /// Records [observation] after validating execution ownership.
  @override
  void consume(FilesystemObservation observation) {
    _require_active();

    _accumulator.consume(observation);
  }

  /// Establishes terminal [status] before capture. A capture or publication
  /// failure leaves the recorded outcome intact and invalidates observation
  /// through the owner.
  @override
  Future<void> finish(ExecutionProgressStatus status) {
    if (!status.is_terminal) {
      throw ArgumentError.value(status, 'status', 'Expected terminal status.');
    }

    _require_active();

    // Record the actual execution outcome before attempting publication.
    // A publication failure must not rewrite this established outcome.
    _detach();
    _status = status;

    final sequence = _sequence;
    if (sequence == null) {
      _publisher.finish(status);
      return Future.value();
    }
    _settling = true;
    return _schedule(
      sequence,
      () => _publisher.finish(status),
    ).whenComplete(() => _settling = false);
  }

  /// Stops snapshot publication without changing execution outcome.
  ///
  /// Used when authoritative observation becomes unavailable.
  /// The execution owner may still establish its actual terminal outcome.
  void stop_publication() {
    _publisher.stop();
  }

  /// Revokes access and releases owned publication resources.
  ///
  /// Does not manufacture a terminal execution outcome.
  /// Repeated revocation has no additional effect.
  void revoke() {
    _detach();
    _revoked = true;

    stop_publication();
  }

  /// Requires the execution to remain started, owned and nonterminal.
  void _require_active() {
    if (!_started) {
      throw StateError('Progress execution has not started.');
    }

    // Revocation and terminal outcome are independent conditions.
    // Neither permits additional measurement or outcome mutation.
    if (_revoked || !is_active) {
      throw StateError('Progress execution is unavailable or terminal.');
    }
  }
}
