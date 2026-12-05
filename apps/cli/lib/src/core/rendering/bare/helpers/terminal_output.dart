import 'dart:io';

import '../../helpers/byte_size_formatter.dart';
import '../../helpers/terminal_text.dart';

import 'ansi_sgr.dart';

/// Provides reusable terminal presentation for line-oriented CLI reports.
///
/// Supports ANSI styling, section headings, aligned properties,
/// human-readable byte sizes and safe filesystem name rendering.
///
/// Output destinations may be substituted for testing or redirection.
///
/// Example:
/// ```dart
/// import 'package:rudra_cli/src/core/rendering/bare/helpers/terminal_output.dart';
///
/// void main() {
///   final output = TerminalOutput(); // returns: TerminalOutput
///
///   output.heading('Verification'); // prints: VERIFICATION with blank lines
///   // prints: Status followed by the aligned value Passed
///   output.field('Status', 'Passed', TerminalOutput.green);
///   output.field('Tests', 128); // prints: Tests followed by the aligned value 128
///
///   // prints: All checks passed. (green on ANSI-capable output)
///   output.writeln(output.color('All checks passed.', TerminalOutput.green));
/// }
/// ```
final class TerminalOutput {
  /// Creates a terminal report writer.
  ///
  /// [sink] optionally supplies an alternative output destination.
  /// Standard output is used when omitted.
  ///
  /// [supports_ansi] optionally overrides ANSI capability detection.
  /// Non-terminal destinations disable ANSI styling by default.
  TerminalOutput({StringSink? sink, bool? supports_ansi})
    : _sink = sink ?? stdout,
      _supports_ansi =
          supports_ansi ??
          (sink == null
              ? stdout.supportsAnsiEscapes
              : sink is Stdout && sink.supportsAnsiEscapes);

  /// Resets active ANSI styling.
  static const reset = '${AnsiSgr.prefix}${AnsiSgr.reset}m';

  /// Enables bold text.
  static const bold = '${AnsiSgr.prefix}${AnsiSgr.bold}m';

  /// Enables dimmed text.
  static const dim = '${AnsiSgr.prefix}${AnsiSgr.dim}m';

  /// Red foreground, typically used for failures.
  static const red = '${AnsiSgr.prefix}${AnsiSgr.red}m';

  /// Green foreground, typically used for successful outcomes.
  static const green = '${AnsiSgr.prefix}${AnsiSgr.green}m';

  /// Yellow foreground, typically used for warnings.
  static const yellow = '${AnsiSgr.prefix}${AnsiSgr.yellow}m';

  /// Blue foreground.
  static const blue = '${AnsiSgr.prefix}${AnsiSgr.blue}m';

  /// Magenta foreground.
  static const magenta = '${AnsiSgr.prefix}${AnsiSgr.magenta}m';

  /// Cyan foreground.
  static const cyan = '${AnsiSgr.prefix}${AnsiSgr.cyan}m';

  /// Default alignment width for property labels.
  static const default_field_width = 24;

  /// Borrowed output destination.
  final StringSink _sink;

  /// Whether the output destination supports ANSI styling.
  final bool _supports_ansi;

  /// Reports whether ANSI styling is enabled.
  bool get supports_ansi => _supports_ansi;

  /// Applies [style] to [value] when ANSI styling is enabled.
  ///
  /// Returns the original value when styling is disabled or empty.
  ///
  /// Multiple styles may be combined.
  ///
  /// Example:
  /// ```dart
  /// import 'package:rudra_cli/src/core/rendering/bare/helpers/terminal_output.dart';
  ///
  /// void main() {
  ///   final output = TerminalOutput(); // returns: TerminalOutput
  ///
  ///   output.color('Success', TerminalOutput.bold + TerminalOutput.green);
  /// }
  /// ```
  String color(String value, String style) {
    if (!_supports_ansi || style.isEmpty) {
      return value;
    }

    return AnsiSgr.apply(value, style);
  }

  /// Escapes terminal control characters contained in [value].
  ///
  /// Returns a printable representation of untrusted text.
  /// Particularly useful for filesystem names and diagnostics.
  ///
  /// Example:
  /// ```dart
  /// import 'package:rudra_cli/src/core/rendering/bare/helpers/terminal_output.dart';
  ///
  /// void main() {
  ///   final output = TerminalOutput(); // returns: TerminalOutput
  ///
  ///   final name = output.safe('example\nfile.txt'); // returns: "example\\x0afile.txt"
  ///   assert(name == r'example\x0afile.txt'); // expected: true
  /// }
  /// ```
  String safe(String value) => TerminalText.escape_controls(value);

  /// Writes [value] followed by a newline.
  ///
  /// An omitted value produces an empty line.
  ///
  /// Already formatted ANSI sequences are preserved.
  /// Untrusted text should first be passed through [safe].
  void writeln([Object? value = '']) {
    _sink.writeln(value);
  }

  /// Writes a visually distinct section heading.
  ///
  /// [value] supplies the heading text.
  /// [style] optionally overrides the default bold cyan styling.
  ///
  /// Example:
  /// ```dart
  /// import 'package:rudra_cli/src/core/rendering/bare/helpers/terminal_output.dart';
  ///
  /// void main() {
  ///   final output = TerminalOutput(); // returns: TerminalOutput
  ///
  ///   output.heading('Traversal result'); // prints: TRAVERSAL RESULT with blank lines
  /// }
  /// ```
  void heading(String value, {String style = '$bold$cyan'}) {
    writeln();
    writeln(color(safe(value).toUpperCase(), style));
    writeln();
  }

  /// Writes an aligned property label and its value.
  ///
  /// [name] identifies the property.
  /// [value] supplies its display value.
  /// Null values are represented as unknown.
  ///
  /// [style] optionally styles the property value.
  /// [width] controls label alignment.
  ///
  /// Example:
  /// ```dart
  /// import 'package:rudra_cli/src/core/rendering/bare/helpers/terminal_output.dart';
  ///
  /// void main() {
  ///   final output = TerminalOutput(); // returns: TerminalOutput
  ///
  ///   // prints: Observed entries followed by the aligned value 128
  ///   output.field('Observed entries', 128, TerminalOutput.green);
  /// }
  /// ```
  void field(
    String name,
    Object? value, [
    String style = '',
    int width = default_field_width,
  ]) {
    final label = safe(name).padRight(width);
    final display = safe(value?.toString() ?? 'unknown');

    writeln('  ${color(label, dim)}${color(display, style)}');
  }

  /// Converts [bytes] into a human-readable binary file size.
  ///
  /// Returns `unknown` when the supplied size is unavailable.
  /// Negative byte counts throw [ArgumentError].
  ///
  /// Example:
  /// ```dart
  /// import 'package:rudra_cli/src/core/rendering/bare/helpers/terminal_output.dart';
  ///
  /// void main() {
  ///   final output = TerminalOutput(); // returns: TerminalOutput
  ///
  ///   assert(output.format_size(1024) == '1.00 KiB'); // expected: true
  ///   assert(output.format_size(512) == '512 B'); // expected: true
  /// }
  /// ```
  String format_size(int? bytes) => ByteSizeFormatter.format(bytes);
}
