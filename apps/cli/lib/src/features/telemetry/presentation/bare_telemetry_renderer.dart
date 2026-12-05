import '../../../core/rendering/bare/helpers/ansi_text.dart';
import '../../../core/rendering/bare/bare_widget_renderer.dart';
import '../../../core/rendering/bare/inline_terminal_region.dart';
import '../../../core/rendering/helpers/terminal_geometry.dart';
import '../../../core/rendering/renderer.dart';
import '../../../core/rendering/theme.dart';

import 'telemetry_view_model.dart';
import 'widgets/telemetry_widget.dart';

/// Renders execution telemetry using Rudra's bare terminal backend.
///
/// Active frames are displayed only when an inline terminal region
/// is available. Noninteractive destinations receive terminal summaries
/// without repeated activity frames or animation escape sequences.
///
/// Example:
/// ```dart
/// import 'package:rudra_cli/src/features/telemetry/presentation/bare_telemetry_renderer.dart';
/// import 'package:rudra_cli/src/features/telemetry/presentation/telemetry_presenter.dart';
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// Future<void> main() async {
///   final source = TelemetrySource(monotonic_now: () => Duration.zero);
///   // returns: TelemetrySource
///   final output = StringBuffer();
///   final renderer = BareTelemetryRenderer(output: output); // returns: BareTelemetryRenderer
///   try {
///     source.begin().finish(ExecutionTelemetryStatus.completed);
///     final snapshot = source.current.execution!; // returns: ExecutionTelemetrySnapshot
///     renderer.render(
///       const TelemetryPresenter().present(snapshot, animation_phase: 0),
///     );
///     assert(output.toString().contains('COMPLETED')); // expected: true
///   } finally {
///     renderer.close();
///     await source.close();
///   }
/// }
/// ```
final class BareTelemetryRenderer implements Renderer<TelemetryViewModel> {
  /// Creates a telemetry renderer borrowing [output].
  ///
  /// [terminal_geometry] enables inline rendering when supplied.
  /// The caller must establish ANSI-capable terminal output first.
  ///
  /// Construction performs no terminal writes.
  BareTelemetryRenderer({
    required StringSink output,
    TerminalGeometry? Function()? terminal_geometry,
  }) : _region = terminal_geometry == null
           ? null
           : InlineTerminalRegion(output: output, geometry: terminal_geometry),
       _summary_renderer = BareWidgetRenderer(
         output: output,
         theme: terminal_geometry == null
             ? TerminalTheme.plain
             : TerminalTheme.ansi,
         ansi_text: AnsiText(enabled: terminal_geometry != null),
       );

  /// Owned inline rendering region, when interactive output is available.
  final InlineTerminalRegion? _region;

  /// Existing widget backend used for permanent summaries.
  final BareWidgetRenderer _summary_renderer;

  /// Renders the supplied [view_model].
  ///
  /// Active frames replace the existing inline region.
  /// Terminal frames release the region and write a permanent summary.
  @override
  void render(TelemetryViewModel view_model) {
    final widget = TelemetryWidget(view_model);

    if (view_model.is_active) {
      _region?.render(widget);

      return;
    }

    _region?.clear();

    _summary_renderer.render(widget);
  }

  /// Releases any remaining inline terminal region.
  ///
  /// The borrowed output destination remains open.
  void close() {
    _region?.clear();
  }
}
