import '../theme.dart';
import 'terminal_widget.dart';

/// A single line of semantically styled terminal text.
///
/// This widget does not wrap its content. The rendering backend
/// sanitizes and truncates text to the available display width.
///
/// Example:
/// ```dart
/// import 'package:rudra_cli/src/core/rendering/theme.dart';
/// import 'package:rudra_cli/src/core/rendering/widgets/terminal_label.dart';
///
/// void main() {
///   final title = TerminalLabel('RUDRA / EXPLORER', role: TerminalRole.title);
///   // returns: TerminalLabel
/// }
/// ```
final class TerminalLabel implements TerminalWidget {
  /// Creates an immutable single-line text widget.
  const TerminalLabel(this.text, {this.role = TerminalRole.text});

  /// Text to display.
  final String text;

  /// Semantic text role.
  final TerminalRole role;

  /// One display row, including when clipping leaves the text empty.
  @override
  int get height => 1;

  /// Builds the label's terminal lines within [constraints].
  ///
  /// Returns the rendered label with its configured terminal role.
  @override
  Iterable<TerminalLine> build(TerminalConstraints constraints) sync* {
    yield TerminalLine(text, role: role);
  }
}
