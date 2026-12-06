import 'dart:async';

import 'package:rudra_target_contracts/rudra_target_observation.dart';

import '../measurement/telemetry_accumulator.dart';
import '../publication/telemetry_snapshot_publisher.dart';
import '../sampling/execution_telemetry_snapshot.dart';
import '../sampling/telemetry_snapshot_sampler.dart';

import 'execution_telemetry_status.dart';

/// Borrowed execution-local telemetry capability.
///
/// The authoritative source owns construction and resource revocation.
/// The execution owner consumes observations and establishes the outcome.
///
/// Example:
/// ```dart
/// final source = TelemetrySource();
/// final execution = source.begin(); // returns: ExecutionTelemetry
///
/// assert(execution.is_active);
///
/// execution.finish(ExecutionTelemetryStatus.completed);
///
/// assert(!execution.is_active);
///
/// await source.close();
/// ```
sealed class ExecutionTelemetry {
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
  void finish(ExecutionTelemetryStatus status);
}

/// Internal owned implementation of the execution telemetry capability.
///
/// Composes measurement, sampling and publication without inspecting the
/// owning source's implementation state.
///
/// This type is not exported through the public SDK library.
///
/// TelemetrySource creates the execution, starts capture, and lends its
/// measurement capability. Retiring a terminal execution revokes that
/// capability and publishes an empty domain.
///
/// Only the telemetry owner drives publication and revocation. This fixture
/// captures an execution that finishes before observing any entries.
///
/// Example:
/// ```dart
/// final snapshots = <ExecutionTelemetrySnapshot>[];
/// final execution = OwnedExecutionTelemetry(
///   execution_id: 1,
///   snapshot_interval: const Duration(milliseconds: 250),
///   publish: snapshots.add,
///   on_failure: Error.throwWithStackTrace,
/// );
/// try {
///   execution.start();
///   execution.finish(ExecutionTelemetryStatus.completed);
///   assert(snapshots.last.status == ExecutionTelemetryStatus.completed);
/// } finally {
///   execution.revoke();
/// }
/// ```
final class OwnedExecutionTelemetry extends ExecutionTelemetry {
  /// Creates an execution owned by an authoritative telemetry source.
  ///
  /// [execution_id] identifies the execution within its source.
  /// [snapshot_interval] controls ordinary active publication.
  /// [publish] accepts immutable execution snapshots.
  /// [on_failure] reports authoritative observation failure.
  /// [monotonic_now] optionally supplies deterministic monotonic timing.
  /// [periodic_timer] optionally supplies deterministic timer construction.
  ///
  /// Construction does not begin sampling or publication.
  OwnedExecutionTelemetry({
    required this.execution_id,
    required Duration snapshot_interval,
    required void Function(ExecutionTelemetrySnapshot) publish,
    required void Function(Object, StackTrace) on_failure,
    Duration Function()? monotonic_now,
    Timer Function(Duration, void Function(Timer))? periodic_timer,
  }) {
    _sampler = TelemetrySnapshotSampler(
      execution_id: execution_id,
      accumulator: _accumulator,
      monotonic_now: monotonic_now,
    );

    _publisher = TelemetrySnapshotPublisher(
      interval: snapshot_interval,
      capture: _sampler.capture,
      publish: publish,
      on_failure: on_failure,
      periodic_timer: periodic_timer,
    );
  }

  /// Positive identifier allocated by the retaining source for this execution.
  @override
  final int execution_id;

  /// Owned measurement accumulator.
  final TelemetryAccumulator _accumulator = TelemetryAccumulator();

  /// Owned monotonic snapshot sampler.
  late final TelemetrySnapshotSampler _sampler;

  /// Owned snapshot publication lifecycle.
  late final TelemetrySnapshotPublisher _publisher;

  /// Established execution activity or terminal outcome.
  ExecutionTelemetryStatus _status = ExecutionTelemetryStatus.active;

  /// Whether the owning source has started this execution.
  bool _started = false;

  /// Whether the owning source has revoked execution access.
  bool _revoked = false;

  /// Whether no terminal outcome has been established. A revoked execution may
  /// still report active when closed without an outcome.
  @override
  bool get is_active => _status == ExecutionTelemetryStatus.active;

  /// Initializes sampling and immediate active publication.
  ///
  /// Must be called only by the owning source.
  /// Initialization failures propagate to that owner.
  void start() {
    if (_started || _revoked) {
      throw StateError('Telemetry execution cannot be started.');
    }

    _started = true;

    // Establish the timing baseline before the publisher requests
    // the initial active snapshot.
    _sampler.start();

    _publisher.start();
  }

  /// Records [observation] after validating execution ownership. Accumulation
  /// failures propagate to the execution owner.
  @override
  void consume(FilesystemObservation observation) {
    _require_active();

    _accumulator.consume(observation);
  }

  /// Establishes terminal [status] before capture. A capture or publication
  /// failure leaves the recorded outcome intact and invalidates observation
  /// through the owner.
  @override
  void finish(ExecutionTelemetryStatus status) {
    if (!status.is_terminal) {
      throw ArgumentError.value(status, 'status', 'Expected terminal status.');
    }

    _require_active();

    // Record the actual execution outcome before attempting publication.
    // A publication failure must not rewrite this established outcome.
    _status = status;

    _publisher.finish(status);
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
    _revoked = true;

    stop_publication();
  }

  /// Requires the execution to remain started, owned and nonterminal.
  void _require_active() {
    if (!_started) {
      throw StateError('Telemetry execution has not started.');
    }

    // Revocation and terminal outcome are independent conditions.
    // Neither permits additional measurement or outcome mutation.
    if (_revoked || !is_active) {
      throw StateError('Telemetry execution is unavailable or terminal.');
    }
  }
}
