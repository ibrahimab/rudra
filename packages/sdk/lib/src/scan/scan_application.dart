import 'dart:async';

import 'package:rudra_analysis/rudra_analysis.dart';
import 'package:rudra_diagnostics/rudra_diagnostics.dart';
import 'package:rudra_events/rudra_events.dart';
import 'package:rudra_progress/rudra_progress.dart';
import 'package:rudra_scope/rudra_scope.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_target_contracts/rudra_target_observation.dart';
import 'package:rudra_traversal/rudra_traversal.dart';
import 'package:uuid/uuid.dart';

import '../filesystem/filesystem_capabilities.dart';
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
  /// [measure_progress] enables initial, periodic and terminal snapshots.
  /// Borrows [instrumentation] when supplied, otherwise owns a local runtime.
  ScanApplication({
    required this.target_id,
    required this.filesystem,
    RudraInstrumentation? instrumentation,
    this.measure_progress = true,
  }) : instrumentation = instrumentation ?? RudraInstrumentation(),
       _owns_instrumentation = instrumentation == null;

  /// Controls optional sampling. Coverage, ranking and diagnostics are independent.
  final bool measure_progress;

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
  ///
  /// [session_events] optionally borrows a private scope for this admission.
  Future<ScanSnapshot> start(
    TargetPath base,
    Object owner, {
    EventPublishers? session_events,
  }) async {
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
      return start(base, owner, session_events: session_events);
    }

    final execution = _ScanExecution(
      owner,
      effective_scope,
      session_events == null
          ? instrumentation.events
          : JoinedPublishers(instrumentation.events, session_events),
      measure_progress,
    );
    _active = execution;
    // A synchronous observer may request retirement during the initial
    // transition. Establish the drain handle before publishing anything.
    execution.done.future.ignore();
    execution.done.complete(_run(execution));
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

  /// Only required processing and native outcomes determine scan success.
  Future<void> _run(_ScanExecution scan) async {
    final transitions = scan.events.publisher<ScanSnapshot>();
    final reports = scan.events.publisher<ScanReport>();
    final issues = scan.events.publisher<InspectionIssue>();
    final lifecycle = scan.observations.publisher<ScanStatus>();
    var outcome = ScanStatus.failed;
    try {
      if (transitions.has_subscribers) transitions.publish(scan.snapshot());
      lifecycle.publish(ScanStatus.running);
      final result = await analyze_filesystem_scope(
        filesystem,
        scan.scope,
        cancellation: scan.cancellation,
        events: scan.events,
      );
      final analysis = result.report;
      if (analysis == null) {
        outcome = ScanStatus.cancelled;
      } else {
        scan.report = ScanReport(
          target_id: target_id,
          requested_base: scan.scope.base,
          established_base: result.traversal.established_base,
          coverage: result.traversal.coverage,
          largest_files: analysis.artifacts_of<LargestFilesArtifact>().single,
        );
        outcome = ScanStatus.completed;
      }
    } on TargetInspectionException catch (error) {
      final issue = scan.failure = InspectionIssue.from_target_exception(error);
      issues.publish(issue);
    } on TraversalDisposalException catch (error) {
      // Unconfirmed native release must retain the host ownership boundary.
      _disposal_failure = error;
    } catch (_) {
      // Required processing failed. Never expose a partial successful ranking.
      outcome = ScanStatus.failed;
    } finally {
      lifecycle.publish(outcome);
      scan.status = outcome;
      if (scan.report case final report?) reports.publish(report);
      if (transitions.has_subscribers) transitions.publish(scan.snapshot());
      scan.observations.dispose();
    }
  }

  /// Cancels [scan] at most once and waits before freeing its resources.
  Future<void> _retire(_ScanExecution scan) =>
      scan.retirement ??= _dispose(scan);

  /// Releases the execution and both observation sources, even on failure.
  Future<void> _dispose(_ScanExecution scan) async {
    scan.cancellation.request();
    try {
      await scan.done.future;
    } finally {
      await Future.wait([scan.progress.close(), scan.diagnostics.close()]);
      if (identical(_active, scan)) _active = null;
    }
  }
}

/// Mutable execution ownership around independently immutable snapshots.
final class _ScanExecution {
  /// Retains a new owner and resolved scope.
  _ScanExecution(
    this.owner,
    this.scope,
    EventPublishers host,
    bool measure_progress,
  ) : progress = ProgressSource(
        events: host.publisher<ExecutionProgressSnapshot>(),
      ),
      diagnostics = InspectionDiagnosticsSource(
        base: scope.base,
        maximum_locations: _location_limit,
      ) {
    events = JoinedPublishers(observations, host);
    // Keep diagnostics independent even when progress is disabled. A source
    // belongs to exactly one execution, so its first local identity is one.
    observations.subscribe<ScanStatus>((status) {
      if (status == ScanStatus.running) {
        diagnostics.begin(execution_id: 1, observations: observations);
      } else if (diagnostics.is_active) {
        diagnostics.finish();
      }
    });
    if (measure_progress) {
      ExecutionProgress? active;
      observations.subscribe<ScanStatus>((status) {
        if (status == ScanStatus.running) {
          active = progress.begin(observations: observations);
        } else {
          active?.finish(switch (status) {
            ScanStatus.completed => ExecutionProgressStatus.completed,
            ScanStatus.cancelled => ExecutionProgressStatus.cancelled,
            _ => ExecutionProgressStatus.failed,
          });
        }
      });
    }
  }

  static const _location_limit = 32;
  final observations = EventRegistry();
  late final EventPublishers events;

  /// Authenticated session identity used for ownership checks.
  final Object owner;

  /// Immutable effective filesystem scope.
  final EffectiveScope scope;

  /// Unpredictable identity independent of diagnostic execution counters.
  final String id = const Uuid().v4();

  /// Cooperative traversal stop signal.
  final cancellation = TraversalCancellation();

  /// Execution measurement source.
  final ProgressSource progress;

  /// Execution diagnostic source, retaining at most 32 distinct locations.
  final InspectionDiagnosticsSource diagnostics;

  /// Current lifecycle status.
  ScanStatus status = ScanStatus.running;

  /// Final historical report when available.
  ScanReport? report;

  /// Terminal target failure when native inspection cannot finalize.
  InspectionIssue? failure;

  /// Completion of the admitted execution.
  final done = Completer<void>();

  /// In-progress disposal, if initiated.
  Future<void>? retirement;

  /// Captures a correlated point-in-time view for the admitting session.
  ScanSnapshot snapshot() => ScanSnapshot(
    status: status,
    id: id,
    progress: progress.is_available
        ? progress.current
        : const ProgressState(execution: null),
    diagnostics: diagnostics.is_available
        ? diagnostics.current
        : const InspectionDiagnosticsState(execution: null),
    report: report,
    failure: failure,
  );
}
