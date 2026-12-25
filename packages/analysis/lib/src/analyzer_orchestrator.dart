import 'dart:async';

import 'package:rudra_target_contracts/rudra_target_observation.dart';
import 'package:rudra_telemetry/rudra_telemetry.dart';

import 'analysis_report.dart';
import 'analytical_artifact.dart';
import 'analyzer.dart';

/// Delegates incremental observations to explicitly composed analyzers.
///
/// Each orchestrator owns one analytical execution.
///
/// Consumption is sequential, including asynchronous analyzers.
/// Finalization is permitted only after consumption has completed.
///
/// Analytical failures terminate the execution without producing
/// a successful report.
///
/// Example:
/// ```dart
/// final entry = FilesystemEntry(
///   path: TargetPath('/workspace/example.txt'),
///   kind: FilesystemEntryKind.regularFile,
///   metadata: FilesystemMetadata(logical_size_bytes: 4096),
/// );
///
/// final observation = FilesystemObservation.success(entry);
///
/// final orchestrator = AnalyzerOrchestrator([
///   LargestFilesAnalyzer(limit: 10),
///   LargestFilesAnalyzer(limit: 100),
/// ]);
///
/// await orchestrator.analyze(observation);
///
/// final report = orchestrator.finalize(); // returns: AnalysisReport
///
/// print(report.artifacts.length); // prints: 2
/// ```
final class AnalyzerOrchestrator {
  /// Takes exclusive ownership of [analyzers] in composition order.
  ///
  /// The supplied collection is defensively copied.
  ///
  /// Throws [ArgumentError] when the same analyzer instance occurs
  /// more than once in the composition.
  ///
  /// Throws [StateError] when an analyzer already belongs to another
  /// analytical execution.
  ///
  /// Consumers must not directly use an analyzer after transferring
  /// its ownership to an orchestrator.
  ///
  /// [before] supplies additional required processors for the same ordered
  /// collection. A failure prevents subsequent delivery and finalization.
  AnalyzerOrchestrator(
    Iterable<Analyzer<AnalyticalArtifact>> analyzers, {
    Iterable<FutureOr<void> Function(FilesystemObservation)> before = const [],
  }) : _analyzers = List<Analyzer<AnalyticalArtifact>>.unmodifiable(analyzers) {
    final seen = Set<Analyzer<AnalyticalArtifact>>.identity();

    // Validate the entire composition before claiming any instance.
    for (final analyzer in _analyzers) {
      if (!seen.add(analyzer)) {
        throw ArgumentError('An analyzer instance may only occur once.');
      }

      if (_claimed[analyzer] == true) {
        throw StateError('Analyzer instance already belongs to an execution.');
      }
    }

    _collection = RequiredCollection<FilesystemObservation>([
      ...before,
      for (final analyzer in _analyzers) analyzer.analyze,
    ]);

    for (final analyzer in _analyzers) {
      _claimed[analyzer] = true;
    }
  }

  /// Weak identity claims preventing accidental cross-execution reuse.
  ///
  /// Does not retain completed analyzers or their analytical state.
  static final _claimed = Expando<bool>('analytical execution ownership');

  /// Operation-local analyzers in composition order.
  final List<Analyzer<AnalyticalArtifact>> _analyzers;

  late final RequiredCollection<FilesystemObservation> _collection;

  /// Lossless live input for an awaited source. The existing immutable
  /// observation is itself the collected value. No history is retained.
  FutureOr<void> Function(FilesystemObservation) get collect =>
      _collection.collect;

  /// Delivers [observation] to the composed analyzers.
  ///
  /// Synchronous analyzers execute without asynchronous suspension.
  ///
  /// When an analyzer returns a future, delivery to subsequent
  /// analyzers resumes only after that future completes successfully.
  ///
  /// Returns immediately when all consumption is synchronous,
  /// otherwise returns a future representing completion.
  ///
  /// Throws [StateError] for overlapping, reentrant or terminal
  /// consumption.
  ///
  /// Analytical failures propagate unchanged and permanently
  /// terminate this execution.
  FutureOr<void> analyze(FilesystemObservation observation) =>
      _collection.collect(observation);

  /// Finalizes the composed analyzers in composition order.
  ///
  /// Returns an immutable report containing their finalized artifacts.
  ///
  /// The caller must establish that its observation source has
  /// completed before invoking this method.
  ///
  /// Throws [StateError] when consumption remains in progress
  /// or execution has already terminated.
  ///
  /// Finalization failures propagate unchanged. No partial report
  /// is returned, and failed finalization cannot be retried.
  AnalysisReport finalize() {
    // Seal before delegating so failed finalization cannot be retried.
    _collection.seal();
    return AnalysisReport([
      for (final analyzer in _analyzers) analyzer.finalize(),
    ]);
  }
}
