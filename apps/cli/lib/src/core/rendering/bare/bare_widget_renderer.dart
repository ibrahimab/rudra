import '../helpers/terminal_text.dart';
import '../theme.dart';
import '../widgets/terminal_widget.dart';
import 'helpers/ansi_control.dart';
import 'helpers/ansi_text.dart';

/// Renders composable terminal widgets using plain or ANSI text.
///
/// Feature-specific renderers supply widget trees. This shared
/// backend owns their final text encoding and output.
///
/// When the constructor receives a width provider, the output is bounded
/// to the current terminal display width.
///
/// When omitted, output is unbounded. This is appropriate for
/// non-interactive commands and avoids truncating filenames,
/// paths, diagnostics, or other meaningful data.
///
/// Both modes sanitize untrusted display text before applying
/// any trusted ANSI styling.
///
/// The backend validates each widget tree's declared height
/// before writing the completed frame.
///
/// It does not:
/// - Read filesystem content or invoke SDK services.
/// - Modify presentation models.
/// - Handle input or application navigation.
/// - Manage terminal modes or lifecycle.
///
/// Example:
/// ```dart
/// import 'dart:io';
///
/// import 'package:rudra_cli/src/core/rendering/bare/bare_widget_renderer.dart';
/// import 'package:rudra_cli/src/core/rendering/widgets/terminal_label.dart';
///
/// void main() {
///   final renderer = BareWidgetRenderer(output: stdout); // returns: BareWidgetRenderer
///
///   renderer.render(const TerminalLabel('RUDRA')); // prints: RUDRA
/// }
/// ```
final class BareWidgetRenderer {
  /// Creates a shared bare terminal rendering backend.
  ///
  /// [output] receives completed frames. The caller retains the sink.
  /// [terminal_columns] optionally returns the current positive width in display
  /// columns on each render. Omit it for unbounded non-interactive output.
  /// [theme] maps semantic roles to styles and defaults to
  /// [TerminalTheme.plain].
  /// [ansi_text] encodes trusted styles and is disabled by default.
  /// [redraw_screen] emits trusted cursor and clear-screen sequences for each
  /// frame. It defaults to false and requires enabled ANSI encoding and a
  /// caller-owned screen. Throws [ArgumentError] if redraw is requested with
  /// ANSI disabled.
  ///
  /// Construction performs no terminal writes.
  BareWidgetRenderer({
    required StringSink output,
    int Function()? terminal_columns,
    TerminalTheme? theme,
    AnsiText ansi_text = const AnsiText(),
    bool redraw_screen = false,
  }) : _output = output,
       _terminal_columns = terminal_columns,
       _theme = theme ?? TerminalTheme.plain,
       _ansi_text = ansi_text,
       _redraw_screen = redraw_screen {
    if (redraw_screen && !ansi_text.enabled) {
      throw ArgumentError('Screen redrawing requires ANSI-enabled output.');
    }
  }

  /// Destination for completed frames.
  final StringSink _output;

  /// Optional terminal width provider.
  final int Function()? _terminal_columns;

  /// Semantic styling configuration.
  final TerminalTheme _theme;

  /// Trusted ANSI styling encoder.
  final AnsiText _ansi_text;

  /// Whether a trusted screen redraw precedes each frame.
  final bool _redraw_screen;

  /// Renders one complete [widget] tree to the borrowed output sink.
  ///
  /// Each widget must produce exactly its declared height in display rows.
  /// Incorrect heights fail with [StateError] before any output is written.
  /// The backend sanitizes each line, truncates to the configured width when
  /// bounded, and applies trusted style codes last.
  ///
  /// Sink and widget failures propagate to the caller. The hosting application
  /// owns terminal restoration after an unsuccessful write.
  void render(TerminalWidget widget) {
    final constraints = TerminalConstraints(columns: _terminal_columns?.call());

    final expected_height = widget.height;

    if (expected_height < 0) {
      throw StateError('A widget cannot declare negative height.');
    }

    final frame = StringBuffer();

    if (_redraw_screen) {
      // Full-screen redraw is explicitly enabled by the hosting
      // application. Reposition the cursor before clearing its display.
      frame.write(AnsiControl.cursor_home);
      frame.write(AnsiControl.clear_screen);
    }

    var actual_height = 0;

    for (final line in widget.build(constraints)) {
      actual_height++;

      if (actual_height > expected_height) {
        throw StateError('The widget tree produced more rows than declared.');
      }

      final columns = constraints.columns;

      final safe_text = columns == null
          ? TerminalText.sanitize(line.text)
          : TerminalText.truncate(line.text, max_columns: columns);

      frame.writeln(
        _ansi_text.format(safe_text, style: _theme.style_for(line.role)),
      );
    }

    if (actual_height != expected_height) {
      throw StateError('The widget tree produced fewer rows than declared.');
    }

    // Layout and encoding finish before output begins.
    _output.write(frame.toString());
  }
}
