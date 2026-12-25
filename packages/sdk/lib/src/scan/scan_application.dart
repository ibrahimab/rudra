import 'dart:async';

import 'package:rudra_analysis/rudra_analysis.dart';
import 'package:rudra_scope/rudra_scope.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_target_contracts/rudra_target_observation.dart';
import 'package:rudra_telemetry/rudra_telemetry.dart';
import 'package:rudra_traversal/rudra_traversal.dart';
import 'package:uuid/uuid.dart';

import '../diagnostics/inspection_diagnostics_source.dart';
import '../filesystem/filesystem_capabilities.dart';
import '../telemetry/telemetry.dart';
import '../telemetry/composition/rudra_instrumentation.dart';
import 'scan_analysis.dart';
import 'scan_models.dart';

/// Owns the authoritative host's single transient scan slot.
///
/// A scan belongs to an authenticated session for its lifetime. Results
/// are retired on session closure or replacement by that session. No
/// execution decisions or scan observations enter the workflow journal.
///
/// Example:
/// ```dart
/// // filesystem comes from the host's configured target.
/// final scans = ScanApplication(target_id: 'local', filesystem: filesystem);
/// final owner = Object();
/// final accepted = await scans.start(TargetPath('/workspace'), owner);
/// try {
///   assert(accepted.status == ScanStatus.running);
/// } finally {
///   await scans.close();
/// }
/// ```
final class ScanApplication {
  /// Borrows [filesystem] and binds completed reports to [target_id].
  /// Borrows [instrumentation] when supplied, otherwise owns a local runtime.
  ScanApplication({
    required this.target_id,
    required this.filesystem,
    RudraInstrumentation? instrumentation,
  }) : instrumentation = instrumentation ?? RudraInstrumentation(),
       _owns_instrumentation = instrumentation == null;

  /// Composition shared with session-scoped capture and host observers.
  final RudraInstrumentation instrumentation;
  final bool _owns_instrumentation;

  /// Configured target identity.
  final String target_id;

  /// Target-derived read-only execution capabilities.
  final FilesystemCapabilities filesystem;

  /// Current owner and execution, retained until retirement.
  _ScanExecution? _active;

  /// Whether this host has stopped admitting scans.
  bool _closed = false;

  /// A native resource failure whose release could not be confirmed.
  TraversalDisposalException? _disposal_failure;

  /// Whether the scan slot has released all session-owned resources.
  bool get resources_released => _active == null && _disposal_failure == null;

  /// Validates [base] before reserving the scan slot for authenticated [owner].
  ///
  /// Returns a typed rejection or an admitted identity. Only the same
  /// owner can replace a completed execution before disconnecting.
  Future<ScanSnapshot> start(TargetPath base, Object owner) async {
    if (_closed || _disposal_failure != null) {
      return const ScanSnapshot(status: ScanStatus.unavailable);
    }
    final previous = _active;
    if (previous != null &&
        (previous.status == ScanStatus.running ||
            previous.retirement != null ||
            !identical(previous.owner, owner))) {
      return const ScanSnapshot(status: ScanStatus.busy);
    }

    final EffectiveScope effective_scope;
    try {
      effective_scope = filesystem.tree_shaking.shake(
        filesystem.scope.entire(base: base),
      );
    } on ArgumentError {
      return const ScanSnapshot(status: ScanStatus.invalid_path);
    }
    if (previous != null) {
      await _retire(previous);
      // Recheck admission after retiring the old scan. Another session may
      // have reserved the slot while native resources were being released.
      return start(base, owner);
    }

    final execution = _ScanExecution(
      owner,
      effective_scope,
      instrumentation.events,
    );
    _active = execution;
    execution.done = instrumentation.telemetry.follow(
      () => instrumentation.telemetry.with_execution(
        execution.id,
        () => _run(execution),
      ),
    );
    execution.done.ignore();
    return execution.snapshot();
  }

  /// Reads [id] only for its admitting [owner].
  ScanSnapshot read(String id, Object owner) {
    final active = _active;
    if (active == null ||
        active.id != id ||
        !identical(active.owner, owner) ||
        active.retirement != null) {
      return const ScanSnapshot(status: ScanStatus.unavailable);
    }
    return active.snapshot();
  }

  /// Requests cooperative cancellation of [owner]'s scan [id].
  ///
  /// Returns the current snapshot. A completed scan stays completed.
  ScanSnapshot cancel(String id, Object owner) {
    final snapshot = read(id, owner);
    if (snapshot.status == ScanStatus.running) _active!.cancellation.request();
    return snapshot;
  }

  /// Cancels and drains an execution associated with a disconnected [owner].
  Future<void> disconnect(Object owner) async {
    final active = _active;
    if (active != null && identical(active.owner, owner)) await _retire(active);
  }

  /// Stops admission and drains execution. Unconfirmed release propagates.
  Future<void> close() async {
    _closed = true;
    final active = _active;
    try {
      if (active != null) await _retire(active);
    } finally {
      if (_owns_instrumentation) await instrumentation.dispose();
    }
    if (_disposal_failure case final failure?) throw failure;
  }

  /// Executes independent measurement, diagnostics and ranking consumers.
  Future<void> _run(_ScanExecution scan) async {
    ExecutionTelemetry? execution;
    var outcome = ExecutionTelemetryStatus.failed;
    try {
      _publish_transition(scan);
      execution = scan.telemetry.begin();
      scan.diagnostics.begin(execution_id: execution.execution_id);
      final result = await analyze_filesystem_scope(
        filesystem,
        scan.scope,
        cancellation: scan.cancellation,
        consumers: [
          execution.consume,
          scan.diagnostics.consume,
          instrumentation.events.publish,
        ],
      );
      instrumentation.events.publish(result.traversal);
      final analysis = result.report;
      if (analysis == null) {
        outcome = ExecutionTelemetryStatus.cancelled;
      } else {
        scan.report = ScanReport(
          target_id: target_id,
          requested_base: scan.scope.base,
          established_base: result.traversal.established_base,
          coverage: result.traversal.coverage,
          largest_files: analysis.artifacts_of<LargestFilesArtifact>().single,
        );
        outcome = ExecutionTelemetryStatus.completed;
      }
    } on TargetInspectionException catch (error) {
      final issue = scan.failure = InspectionIssue(
        code: error.code,
        operation: error.operation,
        path: error.path,
        message: error.message,
      );
      final observation = FilesystemObservation.failure(issue);
      execution?.consume(observation);
      scan.diagnostics.consume(observation);
      instrumentation.events.publish(observation);
    } on TraversalDisposalException catch (error) {
      // Unconfirmed native release must retain the host ownership boundary.
      _disposal_failure = error;
    } catch (_) {
      // Correlated telemetry retains the measurements from failed execution.
      outcome = ExecutionTelemetryStatus.failed;
    } finally {
      try {
        if (scan.diagnostics.is_active) scan.diagnostics.finish();
        if (execution?.is_active ?? false) execution!.finish(outcome);
      } catch (_) {
        scan.report = null;
        outcome = ExecutionTelemetryStatus.failed;
      }
      scan.status = switch (outcome) {
        ExecutionTelemetryStatus.completed => ScanStatus.completed,
        ExecutionTelemetryStatus.cancelled => ScanStatus.cancelled,
        _ => ScanStatus.failed,
      };
      if (scan.report case final report?)
        instrumentation.events.publish(report);
      _publish_transition(scan);
      if (scan.status == ScanStatus.cancelled) {
        instrumentation.telemetry.note_failure(TelemetryFailure.cancelled);
      } else if (scan.status == ScanStatus.failed) {
        instrumentation.telemetry.note_failure(TelemetryFailure.operation);
      }
    }
  }

  /// Taps the real lifecycle snapshot, including terminal coverage and report.
  /// Loss of a source snapshot cannot change an established domain decision.
  void _publish_transition(_ScanExecution scan) {
    try {
      instrumentation.events.publish(scan.snapshot());
    } catch (error, stack) {
      instrumentation.telemetry.diagnose_hook(error, stack);
    }
  }

  /// Cancels [scan] at most once and waits before freeing its resources.
  Future<void> _retire(_ScanExecution scan) =>
      scan.retirement ??= _dispose(scan);

  /// Releases the execution and both observation sources, even on failure.
  Future<void> _dispose(_ScanExecution scan) async {
    scan.cancellation.request();
    try {
      await scan.done;
    } finally {
      await Future.wait([scan.telemetry.close(), scan.diagnostics.close()]);
      if (identical(_active, scan)) _active = null;
    }
  }
}

/// Mutable execution ownership around independently immutable snapshots.
final class _ScanExecution {
  /// Retains a new owner and resolved scope.
  _ScanExecution(this.owner, this.scope, EventHooks<Object> events)
    : telemetry = TelemetrySource(
        events: events.publisher<ExecutionTelemetrySnapshot>(),
      ),
      diagnostics = InspectionDiagnosticsSource(
        base: scope.base,
        maximum_locations: 32,
      );

  /// Authenticated session identity used for ownership checks.
  final Object owner;

  /// Immutable effective filesystem scope.
  final EffectiveScope scope;

  /// Unpredictable identity independent of diagnostic execution counters.
  final String id = const Uuid().v4();

  /// Cooperative traversal stop signal.
  final cancellation = TraversalCancellation();

  /// Execution measurement source.
  final TelemetrySource telemetry;

  /// Execution diagnostic source, retaining at most 32 distinct locations.
  final InspectionDiagnosticsSource diagnostics;

  /// Current lifecycle status.
  ScanStatus status = ScanStatus.running;

  /// Final historical report when available.
  ScanReport? report;

  /// Terminal target failure when native inspection cannot finalize.
  InspectionIssue? failure;

  /// Completion of the admitted execution.
  late final Future<void> done;

  /// In-progress disposal, if initiated.
  Future<void>? retirement;

  /// Captures a correlated point-in-time view for the admitting session.
  ScanSnapshot snapshot() => ScanSnapshot(
    status: status,
    id: id,
    telemetry: telemetry.current,
    diagnostics: diagnostics.current,
    report: report,
    failure: failure,
  );
}
