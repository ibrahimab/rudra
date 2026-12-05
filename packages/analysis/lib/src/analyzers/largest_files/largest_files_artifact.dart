import '../../analytical_artifact.dart';

import 'ranked_file.dart';

/// Represents the finalized largest-files analysis.
///
/// Contains an immutable collection of eligible regular files
/// ranked by descending logical size.
///
/// An incomplete artifact retains useful known candidates,
/// but cannot establish that they outrank regular files whose
/// logical sizes were unavailable.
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
///   final analyzer = LargestFilesAnalyzer(limit: 1)..analyze(observation);
///   // returns: LargestFilesAnalyzer
///
///   final artifact = analyzer.finalize(); // returns: LargestFilesArtifact
///
///   for (final file in artifact.files) {
///     print(file.path.value); // prints: /workspace/example.txt
///     print(file.logical_size_bytes); // prints: 4096
///   }
///
///   print(artifact.is_complete); // prints: true
/// }
/// ```
final class LargestFilesArtifact implements AnalyticalArtifact {
  /// Creates an immutable largest-files artifact.
  ///
  /// [limit] identifies the configured maximum candidate count.
  ///
  /// [files] supplies the finalized ranking in descending logical
  /// size and ascending path order.
  ///
  /// [missing_logical_size_count] identifies observed regular files
  /// that could not participate in logical-size ranking.
  ///
  /// The supplied collection is defensively copied.
  ///
  /// Throws [ArgumentError] for invalid counts or incorrectly
  /// ordered candidates.
  LargestFilesArtifact({
    required this.limit,
    required Iterable<RankedFile> files,
    required this.missing_logical_size_count,
  }) : files = List<RankedFile>.unmodifiable(files) {
    if (limit <= 0) {
      throw ArgumentError.value(limit, 'limit');
    }

    if (this.files.length > limit) {
      throw ArgumentError('Candidate count exceeds the configured limit.');
    }

    if (missing_logical_size_count < 0) {
      throw ArgumentError.value(
        missing_logical_size_count,
        'missing_logical_size_count',
      );
    }

    // Validate the public artifact's ranking invariant without
    // performing another sort.
    for (var index = 1; index < this.files.length; index++) {
      final previous = this.files[index - 1];
      final current = this.files[index];

      final invalid_size =
          previous.logical_size_bytes < current.logical_size_bytes;

      final invalid_tie =
          previous.logical_size_bytes == current.logical_size_bytes &&
          previous.path.value.compareTo(current.path.value) > 0;

      if (invalid_size || invalid_tie) {
        throw ArgumentError('Candidates are incorrectly ranked.');
      }
    }
  }

  /// Configured maximum number of ranked candidates.
  final int limit;

  /// Immutable candidates in descending logical size order.
  ///
  /// Equal-sized files are ordered by their observed path spelling.
  final List<RankedFile> files;

  /// Number of observed regular files with unavailable logical size.
  final int missing_logical_size_count;

  /// Whether every successfully observed regular file supplied
  /// the information required for logical-size ranking.
  ///
  /// Inspection failure observations affect traversal coverage
  /// rather than this property.
  ///
  /// Missing allocated size or identity does not independently
  /// make logical-size ranking incomplete.
  @override
  bool get is_complete => missing_logical_size_count == 0;
}
