import 'package:rudra_sdk/rudra_sdk.dart';

import '../../../core/rendering/helpers/byte_size_formatter.dart';
import '../../../core/rendering/theme.dart';
import '../../../core/rendering/widgets/terminal_widget.dart';

import 'telemetry_view_model.dart';

/// Converts authoritative telemetry snapshots into terminal presentation.
///
/// The presenter owns display formatting, not measurement or lifecycle
/// decisions.
///
/// Example:
/// ```dart
/// import 'package:rudra_cli/src/features/telemetry/presentation/telemetry_presenter.dart';
/// import 'package:rudra_sdk/rudra_sdk.dart';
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
///   final model = TelemetryPresenter().present(snapshot, animation_phase: 12);
///   // returns: TelemetryViewModel
///   assert(model.is_active); // expected: true
/// }
/// ```
final class TelemetryPresenter {
  /// Creates a stateless telemetry presenter.
  ///
  /// Presentation uses backend-independent formatting capabilities
  /// and performs no terminal writes.
  const TelemetryPresenter();

  /// Converts [snapshot] to an immutable presentation model.
  ///
  /// [animation_phase] supplies the nonnegative animation step index.
  /// It controls the activity indicator independently of measured progress.
  /// Throws [ArgumentError] when the animation phase is negative.
  ///
  /// Active presentation uses the latest interval throughput.
  /// Terminal presentation uses the execution-wide average.
  ///
  /// Returns presentation data without modifying the SDK snapshot.
  TelemetryViewModel present(
    ExecutionTelemetrySnapshot snapshot, {
    required int animation_phase,
  }) {
    final active = snapshot.is_active;

    // Live activity reflects the latest measurement interval.
    // Terminal summaries describe throughput over the entire execution.
    final rate = active
        ? snapshot.observations_per_second
        : snapshot.average_observations_per_second;

    final rate_label = rate?.toStringAsFixed(0) ?? 'unknown';

    final elapsed_seconds =
        snapshot.elapsed.inMicroseconds / Duration.microsecondsPerSecond;

    return TelemetryViewModel(
      status: snapshot.status.name.toUpperCase(),
      status_role: switch (snapshot.status) {
        ExecutionTelemetryStatus.active => TerminalRole.path,
        ExecutionTelemetryStatus.completed => TerminalRole.regular_file,
        ExecutionTelemetryStatus.cancelled => TerminalRole.warning,
        ExecutionTelemetryStatus.failed => TerminalRole.error,
      },
      is_active: active,
      animation_phase: animation_phase,
      measurements: [
        TerminalLine('Observed entries: ${snapshot.observed_entries}'),
        TerminalLine('Regular files: ${snapshot.regular_files}'),
        TerminalLine('Directories observed: ${snapshot.directories}'),
        TerminalLine('Other entries: ${snapshot.other_entries}'),
        TerminalLine(
          'Logical bytes observed: '
          '${ByteSizeFormatter.format(snapshot.logical_bytes)}',
        ),
        TerminalLine('Known logical sizes: ${snapshot.known_logical_sizes}'),
        TerminalLine(
          'Missing logical sizes: ${snapshot.missing_logical_sizes}',
          role: snapshot.missing_logical_sizes == 0
              ? TerminalRole.text
              : TerminalRole.warning,
        ),
        TerminalLine(
          'Inspection issues: ${snapshot.inspection_issues}',
          role: snapshot.inspection_issues == 0
              ? TerminalRole.text
              : TerminalRole.warning,
        ),
        TerminalLine('Elapsed: ${elapsed_seconds.toStringAsFixed(3)} s'),
        TerminalLine(
          '${active ? 'Observations/sec' : 'Average observations/sec'}: '
          '$rate_label',
        ),
      ],

      // A permanent analytical report must not include arbitrary unranked
      // candidate paths merely because they were observed last.
      latest_path: active ? snapshot.latest_path?.value : null,
    );
  }
}
