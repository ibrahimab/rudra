import 'analytical_artifact.dart';

/// Represents the collective outcome of an analytical execution.
///
/// Contains finalized, immutable analytical artifacts in composition
/// order.
///
/// A report does not own scan identities, filesystem scopes, traversal
/// policies, observation intervals or persistence information.
///
/// Multiple artifacts of the same type may participate in a report.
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
///   final orchestrator = AnalyzerOrchestrator([LargestFilesAnalyzer(limit: 1)]);
///   // returns: AnalyzerOrchestrator
///   await orchestrator.analyze(observation);
///
///   final report = orchestrator.finalize(); // returns: AnalysisReport
///
///   final artifacts = report.artifacts_of<LargestFilesArtifact>();
///   // returns: List<LargestFilesArtifact>
///
///   for (final artifact in artifacts) {
///     print(artifact.files); // prints: [Instance of 'RankedFile']
///   }
///
///   print(report.is_complete); // prints: true
/// }
/// ```
final class AnalysisReport {
  /// Creates a report containing the supplied [artifacts].
  ///
  /// Copies the collection into an immutable snapshot, preserving
  /// its original order.
  ///
  /// The supplied artifacts must themselves be immutable.
  AnalysisReport(Iterable<AnalyticalArtifact> artifacts)
    : artifacts = List<AnalyticalArtifact>.unmodifiable(artifacts);

  /// Finalized analytical artifacts in composition order.
  final List<AnalyticalArtifact> artifacts;

  /// Whether every constituent artifact is analytically complete.
  ///
  /// An empty report is complete because no analytical question
  /// was left unanswered.
  ///
  /// This property does not represent traversal coverage.
  bool get is_complete => artifacts.every((artifact) => artifact.is_complete);

  /// Returns all artifacts assignable to [T].
  ///
  /// Preserves composition order and returns an immutable collection.
  ///
  /// Returns an empty collection when no matching artifacts exist.
  ///
  /// Example:
  /// ```dart
  /// import 'package:rudra_analysis/rudra_analysis.dart';
  ///
  /// void main() {
  ///   final report = AnalyzerOrchestrator([LargestFilesAnalyzer(limit: 1)])
  ///       .finalize(); // returns: AnalysisReport
  ///
  ///   final largest_files = report.artifacts_of<LargestFilesArtifact>();
  ///   // returns: List<LargestFilesArtifact>
  /// }
  /// ```
  List<T> artifacts_of<T extends AnalyticalArtifact>() =>
      List<T>.unmodifiable(artifacts.whereType<T>());
}
