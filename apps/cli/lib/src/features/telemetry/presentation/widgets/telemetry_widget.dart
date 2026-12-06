import '../../../../core/rendering/theme.dart';
import '../../../../core/rendering/widgets/terminal_column.dart';
import '../../../../core/rendering/widgets/terminal_label.dart';
import '../../../../core/rendering/widgets/terminal_widget.dart';

import '../telemetry_view_model.dart';

import 'indeterminate_activity_widget.dart';
import 'telemetry_measurements_widget.dart';
import 'telemetry_inspection_issues_widget.dart';

/// Composes the complete execution telemetry presentation.
///
/// Active execution includes an animated activity indicator, the latest
/// observed path and a fixed-height inspection diagnostic region.
/// Terminal execution produces a permanent summary.
///
/// The presentation pipeline is:
///
/// ```text
/// ExecutionTelemetrySnapshot
///           |
///           v
/// TelemetryPresenter
///           |
///           v
/// TelemetryViewModel
///           |
///           v
/// TelemetryWidget
///           |
///           v
/// BareWidgetRenderer
/// ```
///
/// Example:
/// ```dart
/// final source = TelemetrySource();
/// try {
///   source.begin();
///   final snapshot = source.current.execution!;
///   final model = const TelemetryPresenter().present(snapshot, animation_phase: 0);
///   // returns: TelemetryViewModel
///   final renderer = BareWidgetRenderer(output: stdout);
///   renderer.render(TelemetryWidget(model));
/// } finally {
///   await source.close();
/// }
/// ```
///
/// Active layout:
/// ```text
/// Execution heading                  1 row
/// Execution status                   1 row
/// Activity indicator                 1 row
/// Measurements                      10 rows
/// Latest observed path               1 row
/// Inspection diagnostics             8 rows
/// Logical size disclaimer            1 row
///                                   -------
/// Total                             23 rows
/// ```
///
/// The inline renderer additionally reserves one terminal row for
/// cursor safety. A complete active display therefore requires at
/// least 24 terminal rows.
final class TelemetryWidget implements TerminalWidget {
  /// Creates the telemetry widget from an immutable [view_model].
  TelemetryWidget(TelemetryViewModel view_model)
    : _column = TerminalColumn(
        children: [
          const TerminalLabel(
            'EXECUTION TELEMETRY',
            role: TerminalRole.heading,
          ),
          TerminalLabel(
            'Status: ${view_model.status}',
            role: view_model.status_role,
          ),
          if (view_model.is_active)
            IndeterminateActivityWidget(phase: view_model.animation_phase),
          TelemetryMeasurementsWidget(view_model.measurements),
          if (view_model.is_active)
            TerminalLabel(
              'Latest observed path: '
              '${view_model.latest_path ?? 'Awaiting observations'}',
              role: TerminalRole.path,
            ),
          if (view_model.is_active) TelemetryInspectionIssuesWidget(view_model),
          const TerminalLabel(
            'Logical sizes do not represent reclaimable storage.',
            role: TerminalRole.muted,
          ),
        ],
      );

  /// Owned widget composition.
  final TerminalColumn _column;

  /// Exact number of rows occupied by the composition.
  @override
  int get height => _column.height;

  /// Builds the complete widget tree using [constraints].
  @override
  Iterable<TerminalLine> build(TerminalConstraints constraints) =>
      _column.build(constraints);
}
