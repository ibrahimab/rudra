/// Independent, observation-driven filesystem analysis capabilities.
///
/// Consumers explicitly compose operation-local analyzers and supply
/// filesystem observations from an independently managed source.
///
/// Analysis does not own traversal, scan execution, persistence
/// or filesystem mutation.
///
/// Example:
/// ```dart
/// final analysis = AnalyzerOrchestrator([LargestFilesAnalyzer(limit: 1)]);
/// await analysis.analyze(FilesystemObservation.success(
///   FilesystemEntry(
///     path: TargetPath('/fixture/example.txt'),
///     kind: FilesystemEntryKind.regularFile,
///     metadata: FilesystemMetadata(logical_size_bytes: 4096),
///   ),
/// ));
/// final report = analysis.finalize(); // returns: AnalysisReport
/// assert(report.artifacts_of<LargestFilesArtifact>().single.files.length == 1);
/// ```
library;

/// Common immutable analytical artifact contract.
export 'src/analytical_artifact.dart';

/// Collective analytical outcome.
export 'src/analysis_report.dart';

/// Observation-driven analyzer contract.
export 'src/analyzer.dart';

/// Explicit analytical execution composition.
export 'src/analyzer_orchestrator.dart';

/// Largest-files analytical capability.
export 'src/analyzers/largest_files/largest_files_analyzer.dart';

/// Finalized largest-files ranking.
export 'src/analyzers/largest_files/largest_files_artifact.dart';

/// Immutable ranked file representation.
export 'src/analyzers/largest_files/ranked_file.dart';

/// Typed retained evidence and retrospective analysis.
export 'src/filesystem_dataset.dart';
