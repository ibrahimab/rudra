import 'dart:async';

import 'package:rudra_target_contracts/rudra_target_observation.dart';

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
/// import 'package:rudra_analysis/rudra_analysis.dart';
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
/// import 'package:rudra_target_contracts/rudra_target_observation.dart';
///
/// Future<void> main() async {
///   final entry = FilesystemEntry(
///     path: TargetPath('/workspace/example.txt'),
///     kind: FilesystemEntryKind.regularFile,
///     metadata: FilesystemMetadata(logical_size_bytes: 4096),
///   ); // returns: FilesystemEntry
///
///   final observation = FilesystemObservation.success(entry);
///   // returns: FilesystemObservation
///
///   final orchestrator = AnalyzerOrchestrator([
///     LargestFilesAnalyzer(limit: 10),
///     LargestFilesAnalyzer(limit: 100),
///   ]); // returns: AnalyzerOrchestrator
///
///   await orchestrator.analyze(observation);
///
///   final report = orchestrator.finalize(); // returns: AnalysisReport
///
///   print(report.artifacts.length); // prints: 2
/// }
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
  AnalyzerOrchestrator(Iterable<Analyzer<AnalyticalArtifact>> analyzers)
    : _analyzers = List<Analyzer<AnalyticalArtifact>>.unmodifiable(analyzers) {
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

  /// Whether observation consumption is currently in progress.
  bool _busy = false;

  /// Whether execution has permanently terminated.
  bool _closed = false;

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
  FutureOr<void> analyze(FilesystemObservation observation) {
    _require_idle();

    _busy = true;

    try {
      for (var index = 0; index < _analyzers.length; index++) {
        final completion = _analyzers[index].analyze(observation);

        if (completion is Future<void>) {
          return _resume(completion, index + 1, observation);
        }
      }

      _busy = false;
    } catch (_) {
      _closed = true;
      _busy = false;

      rethrow;
    }
  }

  /// Awaits [pending] and resumes delivery of [observation]
  /// beginning at [next_index].
  ///
  /// Retains exclusive consumption ownership until all remaining
  /// analytical work has completed.
  ///
  /// Returns a future that propagates any analytical failure.
  Future<void> _resume(
    Future<void> pending,
    int next_index,
    FilesystemObservation observation,
  ) async {
    try {
      await pending;

      for (var index = next_index; index < _analyzers.length; index++) {
        final completion = _analyzers[index].analyze(observation);

        if (completion is Future<void>) {
          await completion;
        }
      }
    } catch (_) {
      _closed = true;

      rethrow;
    } finally {
      _busy = false;
    }
  }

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
    _require_idle();

    // Close before delegation to prevent reentrant finalization
    // and reuse following a partial finalization failure.
    _closed = true;

    return AnalysisReport([
      for (final analyzer in _analyzers) analyzer.finalize(),
    ]);
  }

  /// Rejects overlapping operations and terminal execution reuse.
  ///
  /// Throws [StateError] when execution is busy or closed.
  void _require_idle() {
    if (_closed) {
      throw StateError('Analytical execution is closed.');
    }

    if (_busy) {
      throw StateError('Analytical consumption is in progress.');
    }
  }
}
