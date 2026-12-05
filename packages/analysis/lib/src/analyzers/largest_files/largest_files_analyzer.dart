import 'package:collection/collection.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_target_contracts/rudra_target_observation.dart';

import '../../analyzer.dart';

import 'largest_files_artifact.dart';
import 'ranked_file.dart';

/// Identifies the largest observed regular files by logical size.
///
/// Retains at most [limit] candidates in a private min-heap.
///
/// The worst retained candidate occupies the heap root.
/// Equal logical sizes prefer lexically smaller target-native
/// path strings.
///
/// Hard-linked paths participate independently.
///
/// The analyzer performs no filesystem inspection or I/O.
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
///
///   final analyzer = LargestFilesAnalyzer(limit: 5); // returns: LargestFilesAnalyzer
///
///   analyzer.analyze(observation);
///
///   final artifact = analyzer.finalize(); // returns: LargestFilesArtifact
///
///   print(artifact.files.length); // prints: 1
///   print(artifact.is_complete); // prints: true
/// }
/// ```
final class LargestFilesAnalyzer implements Analyzer<LargestFilesArtifact> {
  /// Creates an independent largest-files analytical execution.
  ///
  /// [limit] identifies the maximum number of retained candidates.
  ///
  /// Throws [ArgumentError] when the supplied limit is not positive.
  ///
  /// Construction performs no filesystem operations.
  LargestFilesAnalyzer({this.limit = default_limit}) {
    if (limit <= 0) {
      throw ArgumentError.value(
        limit,
        'limit',
        'Candidate limit must be positive.',
      );
    }
  }

  /// Default maximum number of ranked regular files.
  static const default_limit = 10;

  /// Maximum number of candidates retained by this execution.
  final int limit;

  /// Bounded heap containing the best candidates encountered.
  ///
  /// Reverses report ordering so that the worst candidate
  /// occupies the min-heap root.
  final _candidates = HeapPriorityQueue<RankedFile>(
    // Reverse the comparator so that the least desirable retained
    // candidate can be accessed without sorting the entire heap.
    (first, second) => _compare_rank(second, first),
  );

  /// Number of regular-file observations without logical size.
  int _missing_logical_size_count = 0;

  /// Whether this analyzer has permanently finalized.
  bool _finalized = false;

  /// Consumes [observation] synchronously.
  ///
  /// Non-regular entries and inspection failure observations
  /// do not participate in ranking.
  ///
  /// Regular files with unavailable logical size are excluded
  /// and contribute to analytical incompleteness.
  ///
  /// Retains only the best [limit] eligible candidates.
  ///
  /// Throws [StateError] after finalization.
  @override
  void analyze(FilesystemObservation observation) {
    _require_open();

    final entry = observation.entry;

    // Inspection failures belong to source coverage. Successfully
    // observed non-regular entries are outside this analyzer's
    // analytical question.
    if (entry == null || entry.kind != FilesystemEntryKind.regularFile) {
      return;
    }

    final metadata = entry.metadata;
    final logical_size = metadata.logical_size_bytes;

    // An unknown logical size cannot be compared against known
    // candidates. The missing information prevents us from
    // establishing a complete logical-size ranking.
    if (logical_size == null) {
      _missing_logical_size_count++;
      return;
    }

    // Retain only the metadata required by the analytical artifact,
    // rather than retaining the original filesystem observation.
    final candidate = RankedFile(
      path: entry.path,
      logical_size_bytes: logical_size,
      allocated_size_bytes: metadata.allocated_size_bytes,
      identity: metadata.identity,
    );

    // Until the heap reaches capacity, every eligible candidate
    // belongs to the current largest-files ranking.
    if (_candidates.length < limit) {
      _candidates.add(candidate);
    } else if (_compare_rank(candidate, _candidates.first) < 0) {
      // Once capacity is reached, a candidate is retained only
      // when it outranks the worst currently retained candidate.
      //
      // Remove the existing candidate before inserting its replacement
      // so retained candidate count never exceeds the limit.
      _candidates.removeFirst();
      _candidates.add(candidate);
    }
  }

  /// Finalizes the accumulated largest-files ranking.
  ///
  /// Returns an immutable artifact ordered from best to worst.
  ///
  /// Only retained candidates are sorted.
  ///
  /// Releases the mutable heap contents after producing the ranking.
  ///
  /// Throws [StateError] when already finalized.
  @override
  LargestFilesArtifact finalize() {
    _require_open();

    // Make finalization terminal before constructing the artifact
    // so the execution cannot be reused if construction fails.
    _finalized = true;

    // Heap ordering guarantees access to the worst candidate,
    // not a complete ranking. Sort only the bounded retained set
    // using the original best-first comparator.
    final files = _candidates.toUnorderedList()..sort(_compare_rank);

    // The analytical artifact replaces the mutable intermediate
    // representation as the owner of the finalized candidates.
    _candidates.clear();

    return LargestFilesArtifact(
      limit: limit,
      files: files,
      missing_logical_size_count: _missing_logical_size_count,
    );
  }

  /// Compares [first] and [second] in best-first report order.
  ///
  /// Returns a negative value when [first] ranks ahead of [second],
  /// a positive value when [second] ranks ahead, or zero when
  /// their ranking representations are equivalent.
  ///
  /// Logical size determines the primary ranking. Exact path
  /// spelling resolves equal logical sizes.
  ///
  /// Optional metadata resolves otherwise indistinguishable
  /// repeated observations of the same path and logical size.
  ///
  /// The comparison precedence is:
  /// - Descending logical size.
  /// - Ascending exact path spelling.
  /// - Available allocated size before unavailable allocated size.
  /// - Descending allocated size.
  /// - Available identity before unavailable identity.
  /// - Ascending filesystem identifier.
  /// - Ascending entry identifier.
  static int _compare_rank(RankedFile first, RankedFile second) {
    // Reverse the natural numeric comparison so larger logical
    // sizes appear before smaller logical sizes in the artifact.
    final size_order = second.logical_size_bytes.compareTo(
      first.logical_size_bytes,
    );

    if (size_order != 0) {
      return size_order;
    }

    // Resolve equal logical sizes through exact observed path
    // spelling. This makes candidate selection at the heap cutoff
    // independent of filesystem enumeration order.
    //
    // Path comparison here establishes ranking order only.
    // It does not establish filesystem path equivalence.
    final path_order = first.path.value.compareTo(second.path.value);

    if (path_order != 0) {
      return path_order;
    }

    // Both observations now represent the same path spelling
    // and logical size. Further comparisons only establish
    // deterministic ordering of their optional metadata.
    //
    // Prefer available allocation information without treating
    // an unavailable allocation as zero bytes.
    final first_allocated = first.allocated_size_bytes;
    final second_allocated = second.allocated_size_bytes;

    if (first_allocated != second_allocated) {
      if (first_allocated == null) {
        return 1;
      }

      if (second_allocated == null) {
        return -1;
      }

      // Both allocated sizes are available. Descending order
      // provides a deterministic secondary metadata comparison.
      //
      // Allocated size never takes precedence over logical size
      // or the observed path.
      return second_allocated.compareTo(first_allocated);
    }

    // Prefer observations containing filesystem identity when
    // all preceding ranking information is equivalent.
    final first_identity = first.identity;
    final second_identity = second.identity;

    // When neither candidate contains identity information,
    // they are equivalent according to all preceding comparisons.
    //
    // Return 0 to indicate equivalent ranking.
    //
    // If only the second candidate contains identity information,
    // return 1 to rank the first candidate after the second.
    if (first_identity == null) {
      return second_identity == null ? 0 : 1;
    }

    // At this point, the first candidate has identity information.
    //
    // If the second candidate does not, return -1 to rank the
    // first candidate before the second, preferring the candidate
    // containing more complete metadata.
    if (second_identity == null) {
      return -1;
    }

    // Both candidates contain identity information.
    //
    // Compare their opaque filesystem identifiers lexically
    // to establish deterministic ordering without assuming
    // any platform-specific identity representation.
    final filesystem_order = first_identity.filesystem_id.compareTo(
      second_identity.filesystem_id,
    );

    // A nonzero comparison means the filesystem identifiers differ.
    //
    // A negative value ranks the first candidate before the second.
    // A positive value ranks the first candidate after the second.
    //
    // Return immediately because filesystem identifier ordering
    // takes precedence over entry identifier ordering.
    //
    // Only continue when the filesystem identifiers are equivalent.
    if (filesystem_order != 0) {
      return filesystem_order;
    }

    // All preceding comparisons are equivalent, including the
    // filesystem identifiers.
    //
    // Compare the entry identifiers as the final tie-breaker.
    // A zero result means both candidates are equivalent across
    // all metadata represented by the ranking.
    return first_identity.entry_id.compareTo(second_identity.entry_id);
  }

  /// Rejects reuse of finalized analytical state.
  ///
  /// Throws [StateError] after finalization.
  void _require_open() {
    if (_finalized) {
      throw StateError('Largest-files analyzer is finalized.');
    }
  }
}
