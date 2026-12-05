import 'package:rudra_target_contracts/rudra_target_contracts.dart';

import '../../validation/validation_exception.dart' show ValidationException;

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
/// import 'package:rudra_sdk/rudra_sdk.dart';
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
///
/// void main() {
///   final snapshot = ExecutionTelemetrySnapshot(
///     execution_id: 1,
///     status: ExecutionTelemetryStatus.active,
///     regular_files: 1,
///     directories: 0,
///     other_entries: 0,
///     inspection_issues: 0,
///     logical_bytes: 1024,
///     missing_logical_sizes: 0,
///     elapsed: const Duration(seconds: 2),
///     sample_elapsed: const Duration(seconds: 1),
///     sample_observations: 1,
///     latest_path: TargetPath('/workspace/example'),
///   ); // returns: ExecutionTelemetrySnapshot
///
///   assert(snapshot.observations_per_second == 1); // expected: true
///   assert(snapshot.average_observations_per_second == 0.5); // expected: true
/// }
/// ```
final class ExecutionTelemetrySnapshot {
  /// Creates a validated immutable execution snapshot.
  ///
  /// [execution_id] is positive and scoped to the source.
  /// [status] labels the active or terminal execution state.
  /// [regular_files] counts successful regular-file observations.
  /// [directories] counts successful directory observations.
  /// [other_entries] counts other successfully observed entry kinds.
  /// [inspection_issues] counts consumed issue observations.
  /// [logical_bytes] sums known regular-file logical sizes in bytes.
  /// [missing_logical_sizes] counts regular files with unavailable size.
  /// [elapsed] is the monotonic duration since execution start.
  /// [sample_elapsed] is the duration since the preceding capture or start.
  /// [sample_observations] counts observations during that same interval.
  /// [latest_path] is null exactly when no observation has been consumed.
  ///
  /// All counts are nonnegative and their combined total must fit in an
  /// integer. Missing sizes cannot exceed the regular-file count. Positive
  /// bytes require at least one known size. The sample duration and count
  /// are bounded by their execution totals. Zero duration is valid and
  /// yields an unavailable rate.
  ///
  /// Throws [ValidationException], a subtype of [ArgumentError], with the
  /// issues established by the registered validators.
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

  /// Logical bytes summed across regular-file observations with known size.
  /// Zero can mean every observed size was missing. Check [known_logical_sizes]
  /// for coverage.
  final int logical_bytes;

  /// Number of regular-file observations without logical size information.
  final int missing_logical_sizes;

  /// Monotonic duration from execution start to snapshot capture.
  final Duration elapsed;

  /// Nonnegative monotonic duration between captures, bounded by [elapsed].
  /// Zero makes the interval rate unavailable.
  final Duration sample_elapsed;

  /// Count of successes and issues consumed within [sample_elapsed], from zero
  /// through [total_observations].
  final int sample_observations;

  /// Exact target-native path of the last consumed success or issue. Null
  /// represents an execution with zero observations.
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
    // Several observations may share one clock tick. Preserve their count
    // while leaving the rate unavailable until elapsed time can be measured.
    if (duration.inMicroseconds == 0) {
      return null;
    }

    // Scale the fractional count per microsecond to observations per second.
    // Dividing first avoids an overflowing integer count-times-scale product.
    return count / duration.inMicroseconds * Duration.microsecondsPerSecond;
  }
}
