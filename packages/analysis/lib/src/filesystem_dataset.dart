import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_target_contracts/rudra_target_observation.dart';
import 'package:rudra_telemetry/rudra_telemetry.dart';

import 'analysis_report.dart';
import 'analytical_artifact.dart';
import 'analyzer.dart';
import 'analyzer_orchestrator.dart';

/// One successful, deeply immutable filesystem observation.
final class TelemetryFilesystemEntry implements TelemetryRecord {
  /// Retains the immutable [entry], including its original target path.
  const TelemetryFilesystemEntry(this.entry);

  /// Historical entry and observed metadata.
  final FilesystemEntry entry;
}

/// One failed inspection, in observation order before diagnostic aggregation.
final class TelemetryInspectionIssue implements TelemetryRecord {
  /// Retains an immutable [issue].
  const TelemetryInspectionIssue(this.issue);

  /// Original path, operation, category and message.
  final InspectionIssue issue;
}

/// Repeatable, lazy view of the filesystem evidence in a sealed window.
/// This establishes integrity of the selected records only. A complete window
/// may cover part of a scan or contain records from several operations.
///
/// ```dart
/// final data = FilesystemDataset(report, execution_id: scan_id);
/// final ranking = await data.analyze([LargestFilesAnalyzer()]);
/// ```
final class FilesystemDataset {
  /// Rejects lossy [report]s. [execution_id] optionally selects one transport
  /// execution. Provenance and traversal coverage must be checked separately.
  FilesystemDataset(this.report, {this.execution_id}) {
    if (!report.is_complete) throw StateError('Incomplete telemetry window.');
  }

  /// Original immutable capture, shared across independent analyses.
  final TelemetryReport report;

  /// Optional producer identity, independent of the capture identifier.
  final String? execution_id;

  /// Replays collected entries and inspection failures in receipt order.
  /// Supply fresh [analyzers] on every call. Failures propagate to the caller.
  Future<AnalysisReport> analyze(
    Iterable<Analyzer<AnalyticalArtifact>> analyzers,
  ) async {
    final execution = AnalyzerOrchestrator(analyzers);
    final collect = execution.collect;
    for (final record in report.records<TelemetryRecord>(
      execution_id: execution_id,
    )) {
      switch (record) {
        case TelemetryFilesystemEntry(:final entry):
          await collect(FilesystemObservation.success(entry));
        case TelemetryInspectionIssue(:final issue):
          await collect(FilesystemObservation.failure(issue));
      }
    }
    return execution.finalize();
  }
}
