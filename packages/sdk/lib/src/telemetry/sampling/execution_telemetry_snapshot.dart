import 'package:rudra_target_contracts/rudra_target_contracts.dart';

import '../execution/execution_telemetry_status.dart';
import '../validation/telemetry_snapshot_validation.dart';

/// Immutable measurements captured during an individual execution.
///
/// Counts describe consumed observations rather than globally unique
/// filesystem objects. Observed directories do not necessarily represent
/// fully enumerated directories.
///
/// Logical bytes include only regular-file observations with known sizes.
/// They do not represent physical allocation or reclaimable storage.
///
/// Example:
/// ```dart
/// print(snapshot.observed_entries);
/// print(snapshot.observations_per_second);
/// print(snapshot.status.is_terminal);
/// ```
final class ExecutionTelemetrySnapshot {
  /// Creates a validated immutable execution snapshot.
  ///
  /// [execution_id] identifies an execution within its source lifetime.
  /// [status] describes its established execution outcome.
  /// [regular_files], [directories] and [other_entries] classify successful
  /// entry observations.
  /// [inspection_issues] counts unsuccessful inspection observations.
  /// [logical_bytes] sums known regular-file logical sizes.
  /// [missing_logical_sizes] counts regular files without logical size.
  /// [elapsed] is the monotonic execution duration.
  /// [sample_elapsed] and [sample_observations] describe the latest
  /// measurement interval.
  /// [latest_path] identifies the last consumed observation, if any.
  ///
  /// Throws a structured [ValidationException], which is an [ArgumentError],
  /// containing all independently established validation failures.
  ExecutionTelemetrySnapshot({
    required this.execution_id,
    required this.status,
    required this.regular_files,
    required this.directories,
    required this.other_entries,
    required this.inspection_issues,
    required this.logical_bytes,
    required this.missing_logical_sizes,
    required this.elapsed,
    required this.sample_elapsed,
    required this.sample_observations,
    required this.latest_path,
  }) {
    telemetry_snapshot_validation.require_valid(this);
  }

  /// Positive source-local execution identifier.
  ///
  /// This is not a durable scan identity or authorization credential.
  final int execution_id;

  /// Established execution activity or terminal outcome.
  final ExecutionTelemetryStatus status;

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

  /// Number of regular-file observations without logical size information.
  final int missing_logical_sizes;

  /// Monotonic duration from execution start to snapshot capture.
  final Duration elapsed;

  /// Monotonic duration of the latest measurement interval.
  final Duration sample_elapsed;

  /// Number of observations consumed during the latest interval.
  final int sample_observations;

  /// Exact target-native path from the latest consumed observation.
  final TargetPath? latest_path;

  /// Whether the execution remains active.
  bool get is_active => status == ExecutionTelemetryStatus.active;

  /// Number of successfully consumed entry observations.
  int get observed_entries => regular_files + directories + other_entries;

  /// Number of consumed entry and inspection issue observations.
  int get total_observations => observed_entries + inspection_issues;

  /// Number of regular-file observations with known logical size.
  int get known_logical_sizes => regular_files - missing_logical_sizes;

  /// Observation throughput during the latest measurement interval.
  ///
  /// Returns null when no measurable time elapsed.
  double? get observations_per_second =>
      _rate(sample_observations, sample_elapsed);

  /// Average observation throughput over the entire execution.
  ///
  /// Returns null when no measurable time elapsed.
  double? get average_observations_per_second =>
      _rate(total_observations, elapsed);

  /// Calculates observations per second over [duration].
  ///
  /// [count] represents the number of observations consumed.
  /// Returns null when the duration cannot establish a meaningful rate.
  static double? _rate(int count, Duration duration) {
    if (duration.inMicroseconds == 0) {
      return null;
    }

    return count / duration.inMicroseconds * Duration.microsecondsPerSecond;
  }
}
