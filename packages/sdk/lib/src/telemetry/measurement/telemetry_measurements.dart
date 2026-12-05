import 'package:rudra_target_contracts/rudra_target_contracts.dart';

/// Immutable capture of execution-local observation measurements.
///
/// Contains no timing, execution lifecycle or publication information.
///
/// Example:
/// ```dart
/// import 'package:rudra_sdk/src/telemetry/measurement/telemetry_measurements.dart';
///
/// void main() {
///   const measurements = TelemetryMeasurements(
///     regular_files: 0,
///     directories: 0,
///     other_entries: 0,
///     inspection_issues: 0,
///     logical_bytes: 0,
///     missing_logical_sizes: 0,
///     latest_path: null,
///   ); // returns: TelemetryMeasurements
///
///   assert(measurements.total_observations == 0); // expected: true
/// }
/// ```
final class TelemetryMeasurements {
  /// Captures accumulated measurement values.
  ///
  /// Entry counters classify successful observations.
  /// [inspection_issues] counts unsuccessful inspection observations.
  /// [logical_bytes] sums known regular-file logical sizes.
  /// [missing_logical_sizes] counts unavailable regular-file sizes.
  /// [latest_path] retains the latest consumed observation's path.
  ///
  /// This internal representation is produced by the accumulator.
  /// Authoritative snapshot validation remains at the snapshot boundary.
  const TelemetryMeasurements({
    required this.regular_files,
    required this.directories,
    required this.other_entries,
    required this.inspection_issues,
    required this.logical_bytes,
    required this.missing_logical_sizes,
    required this.latest_path,
  });

  /// Number of successfully consumed regular-file observations.
  final int regular_files;

  /// Number of successfully consumed directory observations.
  final int directories;

  /// Number of successfully consumed observations of other entry kinds.
  final int other_entries;

  /// Number of consumed unsuccessful inspection observations.
  final int inspection_issues;

  /// Sum of known observed regular-file logical sizes.
  final int logical_bytes;

  /// Number of regular files without observed logical size information.
  final int missing_logical_sizes;

  /// Latest consumed target-native path, if an observation was consumed.
  final TargetPath? latest_path;

  /// Combined successful entry and inspection issue observation count.
  int get total_observations =>
      regular_files + directories + other_entries + inspection_issues;
}
