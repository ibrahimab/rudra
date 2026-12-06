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
/// final report = AnalysisReport([
///   LargestFilesArtifact(
///     limit: 1,
///     files: [
///       RankedFile(
///         path: TargetPath('/workspace/example.txt'),
///         logical_size_bytes: 4096,
///         allocated_size_bytes: null,
///       ),
///     ],
///     missing_logical_size_count: 0,
///   ),
/// ]);
/// final files = report.artifacts_of<LargestFilesArtifact>().single.files;
/// // returns: List<RankedFile>
/// print(files.single.logical_size_bytes); // prints: 4096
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
  /// final report = AnalyzerOrchestrator([LargestFilesAnalyzer(limit: 1)])
  ///     .finalize(); // returns: AnalysisReport
  ///
  /// final largest_files = report.artifacts_of<LargestFilesArtifact>();
  /// // returns: List<LargestFilesArtifact>
  /// ```
  List<T> artifacts_of<T extends AnalyticalArtifact>() =>
      List<T>.unmodifiable(artifacts.whereType<T>());
}
