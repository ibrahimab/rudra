import '../../../../core/rendering/theme.dart';
import '../../../../core/rendering/widgets/terminal_column.dart';
import '../../../../core/rendering/widgets/terminal_label.dart';
import '../../../../core/rendering/widgets/terminal_widget.dart';

import '../telemetry_view_model.dart';

import 'indeterminate_activity_widget.dart';
import 'telemetry_measurements_widget.dart';

/// Composes the complete execution telemetry presentation.
///
/// Active execution includes an animated activity indicator and the
/// latest observed path. Terminal execution produces a permanent summary.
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
/// import 'package:rudra_cli/src/core/rendering/bare/bare_widget_renderer.dart';
/// import 'package:rudra_cli/src/features/telemetry/presentation/telemetry_presenter.dart';
/// import 'package:rudra_cli/src/features/telemetry/presentation/widgets/telemetry_widget.dart';
/// import 'package:rudra_sdk/rudra_sdk.dart';
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
///
/// void main() {
///   final snapshot = ExecutionTelemetrySnapshot(
///     execution_id: 1,
///     status: ExecutionTelemetryStatus.active,
///     regular_files: 120,
///     directories: 15,
///     other_entries: 3,
///     inspection_issues: 2,
///     logical_bytes: 1048576,
///     missing_logical_sizes: 4,
///     elapsed: const Duration(seconds: 2),
///     sample_elapsed: const Duration(seconds: 1),
///     sample_observations: 80,
///     latest_path: TargetPath('/workspace/example.dart'),
///   ); // returns: ExecutionTelemetrySnapshot
///
///   final presenter = TelemetryPresenter(); // returns: TelemetryPresenter
///
///   final view_model = presenter.present(snapshot, animation_phase: 0);
///   // returns: TelemetryViewModel
///
///   final widget = TelemetryWidget(view_model); // returns: TelemetryWidget
///
///   final output = StringBuffer();
///
///   final renderer = BareWidgetRenderer(output: output); // returns: BareWidgetRenderer
///
///   renderer.render(widget);
///
///   print(output.toString());
///   // prints:
///   //   EXECUTION TELEMETRY
///   //   Status: ACTIVE
///   //   [========------------------------]
///   //   Observed entries: 138
///   //   Regular files: 120
///   //   Directories observed: 15
///   //   Other entries: 3
///   //   Logical bytes observed: 1.00 MiB
///   //   Known logical sizes: 116
///   //   Missing logical sizes: 4
///   //   Inspection issues: 2
///   //   Elapsed: 2.000 s
///   //   Observations/sec: 80
///   //   Latest observed path: /workspace/example.dart
///   //   Logical sizes do not represent reclaimable storage.
/// }
/// ```
///
/// Output:
/// ```text
/// EXECUTION TELEMETRY
/// Status: ACTIVE
/// [========------------------------]
/// Observed entries: 138
/// Regular files: 120
/// Directories observed: 15
/// Other entries: 3
/// Logical bytes observed: 1.00 MiB
/// Known logical sizes: 116
/// Missing logical sizes: 4
/// Inspection issues: 2
/// Elapsed: 2.000 s
/// Observations/sec: 80
/// Latest observed path: /workspace/example.dart
/// Logical sizes do not represent reclaimable storage.
/// ```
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
