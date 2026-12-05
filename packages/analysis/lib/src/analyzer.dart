import 'dart:async';

import 'package:rudra_target_contracts/rudra_target_observation.dart';

import 'analytical_artifact.dart';

/// Consumes filesystem observations to answer an analytical question.
///
/// [T] identifies the immutable artifact produced by finalization.
///
/// Each analyzer instance belongs to one analytical execution.
/// Implementations own their configuration, analytical algorithm
/// and intermediate execution state.
///
/// Analyzers may consume observations synchronously or asynchronously.
///
/// Observations must be delivered sequentially, with asynchronous
/// consumption completed before another observation is supplied.
///
/// Finalization is terminal. An analyzer must not be reset or reused
/// for an independent analytical execution.
///
/// Example:
/// ```dart
/// import 'package:rudra_analysis/rudra_analysis.dart';
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
/// import 'package:rudra_target_contracts/rudra_target_observation.dart';
///
/// void main() {
///   final entry = FilesystemEntry(
///     path: TargetPath('/workspace/example.txt'),
///     kind: FilesystemEntryKind.regularFile,
///     metadata: FilesystemMetadata(logical_size_bytes: 4096),
///   ); // returns: FilesystemEntry
///
///   final observation = FilesystemObservation.success(entry);
///   // returns: FilesystemObservation
///   final analyzer = LargestFilesAnalyzer(limit: 10); // returns: LargestFilesAnalyzer
///
///   analyzer.analyze(observation);
///
///   final artifact = analyzer.finalize(); // returns: LargestFilesArtifact
///
///   print(artifact.files); // prints: [Instance of 'RankedFile']
/// }
/// ```
abstract interface class Analyzer<T extends AnalyticalArtifact> {
  /// Consumes one [observation].
  ///
  /// Returns immediately for synchronous consumption or a future
  /// that completes when asynchronous consumption has finished.
  ///
  /// Analytical execution failures propagate to the caller.
  ///
  /// Throws [StateError] when the analyzer has already been
  /// finalized.
  FutureOr<void> analyze(FilesystemObservation observation);

  /// Finalizes the accumulated analytical state.
  ///
  /// Returns an immutable artifact of type [T].
  ///
  /// Must only be called after observation consumption has completed.
  ///
  /// Throws [StateError] when the analyzer has already been
  /// finalized or cannot be finalized in its current state.
  T finalize();
}
