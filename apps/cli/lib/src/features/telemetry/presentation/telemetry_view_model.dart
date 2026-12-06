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
/// final source = TelemetrySource();
/// try {
///   source.begin();
///   final snapshot = source.current.execution!;
///   final view_model = const TelemetryPresenter().present(
///     snapshot,
///     animation_phase: 0,
///   ); // returns: TelemetryViewModel
///   final status = view_model.status;
/// } finally {
///   await source.close();
/// }
/// ```
final class TelemetryViewModel {
  /// Number of rows reserved for live inspection diagnostics.
  ///
  /// The reservation remains constant throughout active execution,
  /// including before any issues have been observed.
  ///
  /// Changing this value affects terminal space requirements, not
  /// the number of diagnostic records retained by the SDK.
  static const inspection_diagnostic_rows = 8;

  /// Creates a telemetry presentation model.
  ///
  /// [status] describes established execution activity.
  /// [status_role] supplies its semantic presentation style.
  /// [is_active] controls whether live activity widgets are visible.
  /// [animation_phase] supplies the nonnegative animation step index.
  /// [measurements] contains semantically styled measurement lines.
  /// [latest_path] optionally supplies the latest observed path.
  /// [inspection_diagnostics] contains at most [inspection_diagnostic_rows]
  /// prepared diagnostic lines.
  ///
  /// Both line collections are defensively copied.
  /// Throws [ArgumentError] for a negative animation phase or an oversized
  /// diagnostic presentation.
  TelemetryViewModel({
    required this.status,
    required this.status_role,
    required this.is_active,
    required this.animation_phase,
    required Iterable<TerminalLine> measurements,
    Iterable<TerminalLine> inspection_diagnostics = const [],
    required this.latest_path,
  }) : measurements = List<TerminalLine>.unmodifiable(measurements),
       inspection_diagnostics = List<TerminalLine>.unmodifiable(
         inspection_diagnostics,
       ) {
    if (animation_phase < 0) {
      throw ArgumentError.value(
        animation_phase,
        'animation_phase',
        'Animation phase cannot be negative.',
      );
    }

    if (this.inspection_diagnostics.length > inspection_diagnostic_rows) {
      throw ArgumentError.value(
        this.inspection_diagnostics.length,
        'inspection_diagnostics',
        'Inspection diagnostics exceed the reserved presentation height.',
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
  /// The table shows an eight-column track with a two-column segment.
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

  /// Immutable human-readable inspection diagnostic lines.
  ///
  /// The collection contains at most [inspection_diagnostic_rows] lines.
  /// Unused presentation rows are reserved by the widget.
  final List<TerminalLine> inspection_diagnostics;

  /// Latest observed path for the live display.
  ///
  /// Null indicates that no path is available or applicable to this frame.
  final String? latest_path;
}
