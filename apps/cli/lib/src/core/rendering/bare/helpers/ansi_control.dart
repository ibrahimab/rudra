/// Encodes trusted ANSI terminal control instructions.
///
/// Unlike terminal text and styling capabilities, these instructions
/// modify cursor position or displayed terminal content.
///
/// The class performs no terminal I/O or capability detection.
/// Consumers are responsible for establishing terminal support and
/// ownership before emitting control instructions.
///
/// Example:
/// ```dart
/// import 'package:rudra_cli/src/core/rendering/bare/helpers/ansi_control.dart';
///
/// void main() {
///   final frame = StringBuffer()
///     ..write(AnsiControl.carriage_return)
///     ..write(AnsiControl.move_cursor_up(2))
///     ..write(AnsiControl.clear_line);
///
///   // The encoded frame moves to the start of the row two rows
///   // above the current cursor and erases that row.
///   assert(frame.toString() == '\r\x1b[2A\x1b[2K'); // expected: true
/// }
/// ```
abstract final class AnsiControl {
  /// ANSI Control Sequence Introducer: ESC followed by `[`.
  static const _prefix = '\x1b[';

  /// Moves the cursor to the beginning of its current row.
  ///
  /// Does not move vertically or erase existing content.
  static const carriage_return = '\r';

  /// Erases the entire current terminal row.
  ///
  /// Includes content both before and after the current cursor position.
  /// Does not reposition the cursor.
  static const clear_line = '${_prefix}2K';

  /// Erases the visible terminal display.
  ///
  /// Does not explicitly clear terminal scrollback or reposition
  /// the cursor. Emulator behavior may differ.
  static const clear_screen = '${_prefix}2J';

  /// Moves the cursor to the terminal's home position.
  ///
  /// Ordinarily the first row and first column, subject to the
  /// terminal's current origin mode.
  static const cursor_home = '${_prefix}H';

  /// Encodes upward cursor movement by [rows] terminal rows.
  ///
  /// Returns an empty string when no movement is requested.
  /// Throws [ArgumentError] for negative row counts.
  ///
  /// The terminal may constrain movement at its physical boundaries.
  /// This operation does not guarantee that the requested rows belong
  /// to the caller.
  ///
  /// Example:
  /// ```dart
  /// import 'package:rudra_cli/src/core/rendering/bare/helpers/ansi_control.dart';
  ///
  /// void main() {
  ///   assert(AnsiControl.move_cursor_up(3) == '\x1b[3A'); // expected: true
  ///   assert(AnsiControl.move_cursor_up(0).isEmpty); // expected: true
  /// }
  /// ```
  static String move_cursor_up(int rows) {
    if (rows < 0) {
      throw ArgumentError.value(
        rows,
        'rows',
        'Cursor movement cannot be negative.',
      );
    }

    // ANSI terminals may interpret a zero parameter as the default
    // movement of one row. Emit no instruction for zero movement.
    if (rows == 0) {
      return '';
    }

    return '$_prefix${rows}A';
  }
}
