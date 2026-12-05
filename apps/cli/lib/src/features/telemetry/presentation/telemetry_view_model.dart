import '../../../core/rendering/theme.dart';
import '../../../core/rendering/widgets/terminal_widget.dart';

/// Immutable presentation model for one execution telemetry frame.
///
/// Contains display-ready values without terminal escape sequences,
/// application services or mutable execution state.
///
/// Normally produced by the telemetry presenter.
///
/// Example:
/// ```dart
/// import 'package:rudra_cli/src/features/telemetry/presentation/telemetry_presenter.dart';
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
///     elapsed: const Duration(seconds: 1),
///     sample_elapsed: const Duration(seconds: 1),
///     sample_observations: 1,
///     latest_path: TargetPath('/workspace/example'),
///   ); // returns: ExecutionTelemetrySnapshot
///
///   final presenter = TelemetryPresenter(); // returns: TelemetryPresenter
///
///   final view_model = presenter.present(snapshot, animation_phase: 0);
///   // returns: TelemetryViewModel
///
///   assert(view_model.status == 'ACTIVE'); // expected: true
///   assert(view_model.is_active); // expected: true
/// }
/// ```
final class TelemetryViewModel {
  /// Creates a telemetry presentation model.
  ///
  /// [status] describes established execution activity.
  /// [status_role] supplies its semantic presentation style.
  /// [is_active] controls whether live activity widgets are visible.
  /// [animation_phase] supplies the nonnegative animation step index.
  /// [measurements] contains semantically styled measurement lines.
  /// [latest_path] optionally supplies the latest observed path.
  ///
  /// The measurement collection is defensively copied.
  /// Throws [ArgumentError] for a negative animation phase.
  TelemetryViewModel({
    required this.status,
    required this.status_role,
    required this.is_active,
    required this.animation_phase,
    required Iterable<TerminalLine> measurements,
    required this.latest_path,
  }) : measurements = List<TerminalLine>.unmodifiable(measurements) {
    if (animation_phase < 0) {
      throw ArgumentError.value(
        animation_phase,
        'animation_phase',
        'Animation phase cannot be negative.',
      );
    }
  }

  /// Human-readable execution status.
  final String status;

  /// Semantic role for execution status presentation.
  final TerminalRole status_role;

  /// Whether the execution remains active.
  final bool is_active;

  /// Step index controlling the indeterminate activity indicator.
  ///
  /// Each increment advances the moving segment by one column along
  /// its track. Upon reaching a boundary, the segment reverses direction.
  ///
  /// Zero represents the initial position at the left boundary.
  /// Nonnegative integer values represent subsequent animation steps.
  /// Negative values are invalid.
  ///
  /// The animation repeats automatically. Values exceeding one complete
  /// cycle are mapped back into that cycle.
  ///
  /// Cycle length depends on available terminal width and segment width.
  /// This value represents neither elapsed time nor execution progress.
  ///
  /// Example for an eight-column track and two-column segment:
  ///
  /// ```text
  /// Phase   Activity indicator
  ///     0   [==------]
  ///     1   [-==-----]
  ///     2   [--==----]
  ///     6   [------==]  Right boundary
  ///     7   [-----==-]  Moving left
  ///    12   [==------]  Cycle repeats
  /// ```
  ///
  /// Presentation advances the phase independently of authoritative
  /// telemetry updates. Increasing it faster changes animation speed,
  /// not the underlying execution's progress.
  final int animation_phase;

  /// Immutable measurement presentation lines.
  final List<TerminalLine> measurements;

  /// Latest observed path for the live display.
  ///
  /// Null indicates that no path is available or applicable to this frame.
  final String? latest_path;
}
