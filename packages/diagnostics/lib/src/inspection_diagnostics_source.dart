import 'dart:async';

import 'package:rudra_events/rudra_events.dart';
import 'package:rudra_events/rudra_state.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_target_contracts/rudra_target_observation.dart';

import 'inspection_diagnostics_accumulator.dart';
import 'inspection_diagnostics_snapshot.dart';
import 'inspection_diagnostics_state.dart';

/// Owns authoritative diagnostics for one filesystem execution.
///
/// Ordinary publication captures changed diagnostic measurements
/// at a configured interval. The final snapshot follows the accepted issue
/// prefix. Slow state subscribers retain only the latest pending value.
///
/// An instance owns one execution and must be closed when its owning
/// composition ends. Finalized diagnostics remain available until then.
///
/// Example:
/// ```dart
/// final source = InspectionDiagnosticsSource(
///   base: TargetPath('/workspace'),
/// );
///
/// try {
///   source.begin(execution_id: 1);
///   source.consume(
///     FilesystemObservation.failure(
///       InspectionIssue(
///         code: TargetInspectionErrorCode.permissionDenied,
///         operation: TargetInspectionOperation.inspect,
///         path: TargetPath('/workspace/private'),
///         message: 'Permission denied.',
///       ),
///     ),
///   );
///   await source.finish();
///
///   final snapshot = source.current.execution!;
///   assert(snapshot.is_final);
///   assert(snapshot.count == 1);
/// } finally {
///   await source.close();
/// }
/// ```
final class InspectionDiagnosticsSource {
  /// Default interval between ordinary diagnostic publications.
  static const default_snapshot_interval = Duration(milliseconds: 250);

  /// Creates an inactive source for the requested [base].
  ///
  /// [snapshot_interval] controls ordinary publication cadence and
  /// must be positive.
  /// [periodic_timer] optionally supplies a timer factory for testing.
  ///
  /// [maximum_locations] optionally limits retained distinct diagnostic
  /// identities. The snapshot describes only retained records when bounded.
  ///
  /// Throws [ArgumentError] for a nonpositive interval or negative bound.
  InspectionDiagnosticsSource({
    required this.base,
    this.snapshot_interval = default_snapshot_interval,
    int? maximum_locations = InspectionDiagnosticsAccumulator.default_limit,
    Timer Function(Duration, void Function(Timer))? periodic_timer,
  }) : _periodic_timer = periodic_timer ?? Timer.periodic,
       _accumulator = InspectionDiagnosticsAccumulator(
         maximum_locations: maximum_locations,
       ) {
    if (snapshot_interval <= Duration.zero) {
      throw ArgumentError.value(
        snapshot_interval,
        'snapshot_interval',
        'Snapshot interval must be positive.',
      );
    }
  }

  /// Requested target-native traversal base.
  final TargetPath base;

  /// Interval between ordinary diagnostic publication opportunities.
  ///
  /// Initial and final snapshots bypass the interval. Finalization drains issues.
  final Duration snapshot_interval;

  /// Timer construction capability.
  final Timer Function(Duration, void Function(Timer)) _periodic_timer;

  /// Owned execution-local diagnostic accumulation.
  final InspectionDiagnosticsAccumulator _accumulator;

  /// Authoritative latest-value publication capability.
  final LatestStateObservation<InspectionDiagnosticsState> _observation =
      LatestStateObservation(const InspectionDiagnosticsState(execution: null));

  Timer? _timer;
  EventSubscription? _issues;

  /// Total failures, including omitted diagnostic locations.
  int get total_issues => _accumulator.count;

  int? _execution_id;

  bool _active = false;

  bool _dirty = false;

  /// Whether diagnostic consumption remains available for this execution.
  bool get is_active => _active;

  /// Whether this slice can currently contribute to a composite snapshot.
  bool get is_available => _observation.is_available;

  /// Current authoritative diagnostic state.
  ///
  /// Throws when observation has failed or the source has been closed.
  InspectionDiagnosticsState get current => _observation.current;

  /// Observes established diagnostic state and subsequent changes.
  ///
  /// Publication coalesces pending values for slow subscribers.
  Stream<InspectionDiagnosticsState> observe() => _observation.observe();

  /// Establishes a diagnostic execution with the supplied [execution_id].
  ///
  /// The identifier correlates independently composed state slices.
  /// Publishes an initial empty snapshot and starts ordinary publication.
  ///
  /// Throws [ArgumentError] for a nonpositive identifier.
  /// Throws [StateError] if the source cannot begin another execution.
  ///
  /// [observations] supplies issue-only notifications until finish or close.
  void begin({required int execution_id, EventRegistry? observations}) {
    _observation.require_available();

    if (execution_id <= 0) {
      throw ArgumentError.value(execution_id, 'execution_id');
    }

    if (_execution_id != null) {
      throw StateError('A diagnostic execution is already retained.');
    }

    _execution_id = execution_id;
    _active = true;

    try {
      _publish(is_final: false);

      _issues = observations?.subscribe<InspectionIssue>((issue) {
        try {
          _accumulator.consume_issue(issue);
          _dirty = true;
        } catch (error, stack) {
          _invalidate(error, stack);
          rethrow;
        }
      }, on_loss: (loss) => _invalidate(loss, StackTrace.current));
      _timer = _periodic_timer(snapshot_interval, (_) => _publish_changed());
    } catch (error, stack_trace) {
      _invalidate(error, stack_trace);

      rethrow;
    }
  }

  /// Consumes [observation] during an active diagnostic execution.
  ///
  /// Successful observations leave diagnostic measurements unchanged.
  /// Failed inspections are aggregated for subsequent publication.
  ///
  /// Throws [StateError] when the execution is inactive or unavailable.
  /// Throws [RangeError] if diagnostic accumulation would overflow.
  void consume(FilesystemObservation observation) {
    _require_active();

    if (_accumulator.consume(observation)) {
      _dirty = true;
    }
  }

  /// Finalizes diagnostic consumption and publishes the retained facts.
  ///
  /// Further consumption is prohibited. Finalization does not establish
  /// the execution's analytical or traversal outcome.
  ///
  /// Throws [StateError] when the execution is not active.
  /// Returns after admitted issues have been aggregated. The application
  /// need not wait for this observation boundary.
  Future<void> finish() {
    _require_active();

    // Stop ordinary publication before establishing final state so
    // delayed timer callbacks cannot overwrite finalized diagnostics.
    _active = false;

    _stop_timer();

    final issues = _issues;
    if (issues != null) {
      return issues.done.then((_) {
        if (is_available) _finalize();
      });
    }
    _finalize();
    return Future.value();
  }

  void _finalize() {
    try {
      _publish(is_final: true);
    } catch (error, stack_trace) {
      _invalidate(error, stack_trace);

      rethrow;
    }
  }

  /// Revokes diagnostic consumption and closes observation resources.
  ///
  /// Repeated closure returns the existing observation close operation.
  /// Closure does not manufacture a finalized execution snapshot.
  Future<void> close() {
    _active = false;

    _stop_timer();

    return _observation.close();
  }

  /// Requires an available active execution.
  void _require_active() {
    _observation.require_available();

    if (!_active) {
      throw StateError('Diagnostic execution is not active.');
    }
  }

  /// Publishes changed measurements during an active execution.
  void _publish_changed() {
    // Successful entry observations cannot change diagnostic state.
    // Avoid allocating identical snapshots at every timer tick.
    if (!_active || !_dirty) {
      return;
    }

    try {
      _publish(is_final: false);
    } catch (error, stack_trace) {
      _invalidate(error, stack_trace);
    }
  }

  /// Captures and publishes diagnostic state.
  ///
  /// [is_final] establishes whether observation consumption has ended.
  void _publish({required bool is_final}) {
    final snapshot = InspectionDiagnosticsSnapshot(
      execution_id: _execution_id!,
      base: base,
      is_final: is_final,
      records: _accumulator.capture(),
      omitted: _accumulator.omitted,
    );

    _observation.publish(InspectionDiagnosticsState(execution: snapshot));

    // Clear the dirty marker only after authoritative publication
    // has successfully accepted the new immutable snapshot.
    _dirty = false;
  }

  /// Stops ordinary diagnostic publication.
  void _stop_timer() {
    _issues?.cancel();
    _timer?.cancel();
    _timer = null;
  }

  /// Invalidates authoritative observation using the original failure.
  void _invalidate(Object error, StackTrace stack_trace) {
    _active = false;

    _stop_timer();

    _observation.invalidate(error, stack_trace);
  }
}
