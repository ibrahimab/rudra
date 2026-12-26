import '../execution/execution_progress_status.dart';
import '../measurement/progress_accumulator.dart';

import 'execution_progress_snapshot.dart';

/// Contextualizes accumulated measurements with monotonic execution time.
///
/// Owns the execution start reading and previous sample baseline.
/// Does not schedule samples or publish their results.
///
/// Example:
/// ```dart
/// var now = Duration.zero;
///
/// final sampler = ProgressSnapshotSampler(
///   execution_id: 1,
///   accumulator: ProgressAccumulator(),
///   monotonic_now: () => now,
/// );
///
/// sampler.start();
///
/// now = const Duration(seconds: 2);
///
/// final snapshot = sampler.capture(ExecutionProgressStatus.active);
/// // returns: ExecutionProgressSnapshot
///
/// assert(snapshot.elapsed == const Duration(seconds: 2));
/// ```
final class ProgressSnapshotSampler {
  /// Creates an inactive sampler for [execution_id].
  ///
  /// [accumulator] supplies captured observation measurements.
  /// [monotonic_now] optionally replaces stopwatch-based timing.
  /// Construction does not start execution timing.
  ProgressSnapshotSampler({
    required this.execution_id,
    required ProgressAccumulator accumulator,
    Duration Function()? monotonic_now,
  }) : _accumulator = accumulator,
       _clock = monotonic_now ?? _stopwatch_clock();

  /// Source-local identity attributed to every captured snapshot.
  final int execution_id;

  /// Borrowed execution-local measurement capability.
  final ProgressAccumulator _accumulator;

  /// Monotonic timing capability.
  final Duration Function() _clock;

  /// Initial clock reading, or null before timing starts.
  Duration? _started_at;

  /// Elapsed duration established by the previous successful sample.
  Duration _previous_elapsed = Duration.zero;

  /// Observation count established by the previous successful sample.
  int _previous_observations = 0;

  /// Establishes the execution's monotonic timing baseline.
  ///
  /// Throws [StateError] if timing has already been initialized.
  void start() {
    if (_started_at != null) {
      throw StateError('Progress sampling already started.');
    }

    _started_at = _clock();
  }

  /// Reads the monotonic clock at an admission boundary before queued work.
  Duration timestamp() => _clock();

  /// Captures immutable execution measurements for the supplied [status].
  /// Supply [at] from [timestamp] when processing a delayed sample.
  ///
  /// Returns a validated snapshot describing the entire execution and
  /// latest measurement interval.
  ///
  /// Throws when timing is unavailable, the monotonic clock regresses,
  /// or captured measurements violate snapshot invariants.
  ExecutionProgressSnapshot capture(
    ExecutionProgressStatus status, {
    Duration? at,
  }) {
    final elapsed = _read_elapsed(at ?? _clock());

    final measurements = _accumulator.capture();

    final observations = measurements.total_observations;

    final snapshot = ExecutionProgressSnapshot(
      execution_id: execution_id,
      status: status,
      regular_files: measurements.regular_files,
      directories: measurements.directories,
      other_entries: measurements.other_entries,
      inspection_issues: measurements.inspection_issues,
      logical_bytes: measurements.logical_bytes,
      missing_logical_sizes: measurements.missing_logical_sizes,
      elapsed: elapsed,
      sample_elapsed: elapsed - _previous_elapsed,
      sample_observations: observations - _previous_observations,
      latest_path: measurements.latest_path,
    );

    // Advance the sampling baseline only after the new snapshot has
    // successfully satisfied all mandatory validation rules.
    _previous_elapsed = elapsed;
    _previous_observations = observations;

    return snapshot;
  }

  /// Returns the current monotonic duration since execution start.
  ///
  /// Rejects uninitialized timing and clock regression.
  Duration _read_elapsed(Duration at) {
    final started_at = _started_at;

    if (started_at == null) {
      throw StateError('Progress sampling has not started.');
    }

    final elapsed = at - started_at;

    // A regressing clock would produce negative sample durations and
    // misleading throughput. Treat it as authoritative sampling failure.
    if (elapsed < _previous_elapsed) {
      throw StateError('Progress clock moved backwards.');
    }

    return elapsed;
  }

  /// Creates a clock that starts its stopwatch on the first reading.
  ///
  /// Returns a monotonic elapsed-duration function.
  static Duration Function() _stopwatch_clock() {
    final stopwatch = Stopwatch();

    return () {
      if (!stopwatch.isRunning) {
        stopwatch.start();
      }

      return stopwatch.elapsed;
    };
  }
}
