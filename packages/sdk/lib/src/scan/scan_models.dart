import 'package:rudra_analysis/rudra_analysis.dart';
import 'package:rudra_diagnostics/rudra_diagnostics.dart';
import 'package:rudra_progress/rudra_progress.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_target_contracts/rudra_target_observation.dart';
import 'package:rudra_traversal/rudra_traversal.dart';

/// Admission or execution status of a connected scan.
enum ScanStatus {
  /// The admitted scan is still traversing or finalizing.
  running,

  /// Traversal finished and produced a ranking, possibly with partial coverage.
  completed,

  /// The scan stopped cooperatively before producing a ranking.
  cancelled,

  /// The scan could not complete its execution.
  failed,

  /// The target rejected the submitted path syntax.
  invalid_path,

  /// This host's scan slot is occupied.
  busy,

  /// The host has no scan capability or the session does not own this scan.
  unavailable,
}

/// Historical report for a finalized largest-files scan.
///
/// Coverage refers to the requested traversal. [largest_files] reports
/// analytical completeness over observed entries independently.
///
/// Example:
/// ```dart
/// // report is the completed snapshot's report.
/// final ranking_complete = report.largest_files.is_complete;
/// final coverage_complete = report.coverage.is_complete;
/// ```
final class ScanReport {
  /// Binds target provenance, requested and established paths and artifacts.
  ///
  /// [established_base] is null if inspection could not establish the base.
  const ScanReport({
    required this.target_id,
    required this.requested_base,
    required this.established_base,
    required this.coverage,
    required this.largest_files,
  });

  /// Stable configured target identifier.
  final String target_id;

  /// Target-native root as submitted.
  final TargetPath requested_base;

  /// Verified root spelling, when established.
  final TargetPath? established_base;

  /// Final accounting for the intended traversal under its policies.
  final TraversalCoverage coverage;

  /// Bounded ranking and its independent completeness evidence.
  final LargestFilesArtifact largest_files;
}

/// Immutable view of admission, current activity or terminal scan results.
///
/// Connected scans retain a bounded sample of diagnostic locations. Diagnostic
/// totals include omitted issues. Traversal coverage is tracked separately.
///
/// Example:
/// ```dart
/// // scans is the ScanService of an authenticated RudraSdk.
/// final snapshot = await scans.start(TargetPath('/workspace'));
/// assert(snapshot.status != ScanStatus.running || snapshot.id != null);
/// ```
final class ScanSnapshot {
  /// Creates a view with optional admitted identity and execution facts.
  const ScanSnapshot({
    required this.status,
    this.id,
    this.progress = const ProgressState(execution: null),
    this.diagnostics = const InspectionDiagnosticsState(execution: null),
    this.report,
    this.failure,
  });

  /// Current admission or execution status.
  final ScanStatus status;

  /// Host-issued identity, available only to the admitting session.
  final String? id;

  /// Whether an existing measurement source still has work to publish.
  /// A terminal [status] and [report] are authoritative even while true.
  bool get observations_pending =>
      progress.execution?.is_active == true ||
      diagnostics.execution?.is_final == false;

  /// Latest execution measurements for the admitted scan.
  final ProgressState progress;

  /// Latest diagnostic sample for the admitted scan.
  final InspectionDiagnosticsState diagnostics;

  /// Final report when traversal and analysis have both finished.
  final ScanReport? report;

  /// Terminal target inspection failure, when the scan could not finalize.
  final InspectionIssue? failure;
}
