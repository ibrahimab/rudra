import '../../../../core/rendering/theme.dart';
import '../../../../core/rendering/widgets/terminal_widget.dart';

import '../telemetry_view_model.dart';

/// Displays inspection diagnostics within a fixed-height terminal region.
///
/// Empty rows remain reserved throughout active execution. This prevents
/// newly established diagnostics from changing the height of the
/// surrounding inline redraw region.
///
/// Example:
/// ```dart
/// final source = TelemetrySource();
/// try {
///   source.begin();
///   final snapshot = source.current.execution!;
///   final model = const TelemetryPresenter().present(snapshot, animation_phase: 0);
///   // returns: TelemetryViewModel
///   final widget = TelemetryInspectionIssuesWidget(model);
///   final rows = widget.build(TerminalConstraints(columns: 80));
///   // returns: Iterable<TerminalLine>
///   assert(rows.length == 8);
/// } finally {
///   await source.close();
/// }
/// ```
final class TelemetryInspectionIssuesWidget implements TerminalWidget {
  /// Creates a fixed-height widget using the immutable diagnostic
  /// lines supplied by [view_model].
  TelemetryInspectionIssuesWidget(TelemetryViewModel view_model)
    : _lines = view_model.inspection_diagnostics;

  /// Borrowed immutable presentation lines.
  final List<TerminalLine> _lines;

  /// Number of occupied rows, including reserved empty rows.
  @override
  int get height => TelemetryViewModel.inspection_diagnostic_rows;

  /// Builds diagnostic rows followed by reserved empty rows.
  ///
  /// [constraints] are applied by the surrounding terminal renderer,
  /// including sanitization and width truncation.
  @override
  Iterable<TerminalLine> build(TerminalConstraints constraints) sync* {
    yield* _lines;

    // Reserve all remaining rows even when no diagnostic content exists.
    // Growing or shrinking this region would invalidate redraw ownership.
    for (var index = _lines.length; index < height; index++) {
      yield const TerminalLine('', role: TerminalRole.muted);
    }
  }
}
