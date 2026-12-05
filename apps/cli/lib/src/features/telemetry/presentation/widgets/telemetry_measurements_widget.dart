import '../../../../core/rendering/widgets/terminal_widget.dart';

/// Displays immutable, presentation-ready telemetry measurements.
///
/// The widget performs no application measurement or state observation.
///
/// Example:
/// ```dart
/// import 'package:rudra_cli/src/core/rendering/bare/bare_widget_renderer.dart';
/// import 'package:rudra_cli/src/core/rendering/theme.dart';
/// import 'package:rudra_cli/src/core/rendering/widgets/terminal_widget.dart';
/// import 'package:rudra_cli/src/features/telemetry/presentation/widgets/telemetry_measurements_widget.dart';
///
/// void main() {
///   final widget = TelemetryMeasurementsWidget([
///     const TerminalLine('Regular files: 120'),
///     const TerminalLine('Directories observed: 15'),
///     const TerminalLine('Inspection issues: 2', role: TerminalRole.warning),
///   ]);
///
///   final output = StringBuffer();
///
///   final renderer = BareWidgetRenderer(output: output);
///
///   renderer.render(widget);
///
///   print(output.toString());
/// }
/// ```
///
/// Output:
/// ```text
/// Regular files: 120
/// Directories observed: 15
/// Inspection issues: 2
/// ```
final class TelemetryMeasurementsWidget implements TerminalWidget {
  /// Creates a measurement widget from [measurements].
  ///
  /// The supplied collection is copied and retained immutably.
  TelemetryMeasurementsWidget(Iterable<TerminalLine> measurements)
    : measurements = List<TerminalLine>.unmodifiable(measurements);

  /// Measurement lines in presentation order.
  final List<TerminalLine> measurements;

  /// Number of rows occupied by the measurements.
  @override
  int get height => measurements.length;

  /// Returns the prepared measurement lines.
  ///
  /// The rendering backend applies [constraints] and semantic styling.
  @override
  Iterable<TerminalLine> build(TerminalConstraints constraints) => measurements;
}
