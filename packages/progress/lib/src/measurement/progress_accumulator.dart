import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_target_contracts/rudra_target_observation.dart';

import 'progress_measurements.dart';

/// Accumulates bounded filesystem observation measurements.
///
/// Repeated observations are counted independently. No filesystem
/// inventory or unbounded observation history is retained.
///
/// Inspection failures contribute a count and the latest observation
/// path. Detailed failure records belong to the diagnostics capability.
///
/// This capability performs no timing, snapshot publication, filesystem
/// I/O or execution lifecycle management.
///
/// Example:
/// ```dart
/// final accumulator = ProgressAccumulator();
///
/// accumulator.consume(
///   FilesystemObservation.success(
///     FilesystemEntry(
///       path: TargetPath('/workspace/example'),
///       kind: FilesystemEntryKind.regularFile,
///       metadata: FilesystemMetadata(logical_size_bytes: 1024),
///     ),
///   ),
/// );
///
/// final measurements = accumulator.capture(); // returns: ProgressMeasurements
///
/// assert(measurements.regular_files == 1);
/// assert(measurements.logical_bytes == 1024);
/// ```
final class ProgressAccumulator {
  /// Creates an empty execution-local measurement accumulator.
  ProgressAccumulator();

  /// Number of successfully consumed regular-file observations.
  int _regular_files = 0;

  /// Number of successfully consumed directory observations.
  int _directories = 0;

  /// Number of successfully consumed observations of other entry kinds.
  int _other_entries = 0;

  /// Number of consumed unsuccessful inspection observations.
  int _inspection_issues = 0;

  /// Sum of known observed regular-file logical sizes.
  int _logical_bytes = 0;

  /// Number of regular files without observed logical size information.
  int _missing_logical_sizes = 0;

  /// Exact target-native path of the latest successfully consumed observation.
  TargetPath? _latest_path;

  /// Consumes [observation] and updates bounded measurement state.
  ///
  /// Successful entry observations and inspection failures are measured
  /// separately.
  ///
  /// Throws [RangeError] when logical byte aggregation or the inspection
  /// issue count exceeds the native integer representation. The rejected
  /// observation is not counted.
  void consume(FilesystemObservation observation) {
    final entry = observation.entry;

    // Unsuccessful inspections contribute to activity measurements,
    // but cannot establish successful entry classifications or sizes.
    // Detailed diagnostic retention belongs to an independent consumer.
    if (entry == null) {
      consume_issue(observation.issue!);
    } else {
      consume_entry(entry);
    }
  }

  /// Measures a failed inspection at [issue]'s exact path.
  void consume_issue(InspectionIssue issue) {
    final next_count = _inspection_issues + 1;

    if (next_count <= _inspection_issues) {
      throw RangeError('Inspection issue count overflowed.');
    }

    _inspection_issues = next_count;
    _latest_path = issue.path;
  }

  /// Measures [entry] in constant space without creating an observation wrapper.
  void consume_entry(FilesystemEntry entry) {
    _consume_entry(entry);

    // Advance the latest path only after successful measurement.
    // Failed accumulation must not imply that an entry was consumed.
    _latest_path = entry.path;
  }

  /// Returns an immutable capture of the current accumulated measurements.
  ///
  /// Subsequent consumption cannot mutate a previously captured value.
  ProgressMeasurements capture() {
    return ProgressMeasurements(
      regular_files: _regular_files,
      directories: _directories,
      other_entries: _other_entries,
      inspection_issues: _inspection_issues,
      logical_bytes: _logical_bytes,
      missing_logical_sizes: _missing_logical_sizes,
      latest_path: _latest_path,
    );
  }

  /// Classifies and measures a successfully inspected [entry].
  void _consume_entry(FilesystemEntry entry) {
    switch (entry.kind) {
      case FilesystemEntryKind.regularFile:
        _consume_regular_file(entry);

      case FilesystemEntryKind.directory:
        _directories++;

      default:
        // Symbolic links and other entries are counted, but their
        // metadata must not contribute to regular-file logical bytes.
        _other_entries++;
    }
  }

  /// Accounts for one regular-file [entry] and its observed logical size.
  void _consume_regular_file(FilesystemEntry entry) {
    final size = entry.metadata.logical_size_bytes;

    if (size == null) {
      // Unavailable size is distinct from an observed zero-byte file.
      _missing_logical_sizes++;
    } else {
      _logical_bytes = _add_logical_bytes(size);
    }

    // Count the file only after its size measurement has been accepted.
    _regular_files++;
  }

  /// Adds a known nonnegative logical [size] to the accumulated byte total.
  ///
  /// Returns the new aggregate without mutating the accumulator.
  /// Throws [RangeError] if native integer arithmetic wraps.
  int _add_logical_bytes(int size) {
    final next = _logical_bytes + size;

    // Adding nonnegative bytes cannot reduce the mathematical total.
    // A decrease means the aggregate cannot be represented.
    if (next < _logical_bytes) {
      throw RangeError('Observed logical byte total overflowed.');
    }

    return next;
  }
}
