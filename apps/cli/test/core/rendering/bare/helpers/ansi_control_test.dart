import 'package:rudra_cli/src/core/rendering/bare/helpers/ansi_control.dart';
import 'package:test/test.dart';

/// Verifies exact trusted control sequences and zero-distance handling without
/// writing to a terminal.
void main() {
  group('AnsiControl', () {
    test('encodes trusted terminal control primitives', () {
      expect(AnsiControl.carriage_return, '\r');
      expect(AnsiControl.clear_line, '\x1b[2K');
      expect(AnsiControl.clear_screen, '\x1b[2J');
      expect(AnsiControl.cursor_home, '\x1b[H');
    });

    test('encodes upward cursor movement', () {
      expect(AnsiControl.move_cursor_up(1), '\x1b[1A');
      expect(AnsiControl.move_cursor_up(12), '\x1b[12A');
    });

    test('zero movement emits no terminal instruction', () {
      expect(AnsiControl.move_cursor_up(0), isEmpty);
    });

    test('rejects negative cursor movement', () {
      expect(() => AnsiControl.move_cursor_up(-1), throwsArgumentError);
    });

    test('composes reusable instructions in explicit order', () {
      final output = StringBuffer()
        ..write(AnsiControl.carriage_return)
        ..write(AnsiControl.move_cursor_up(2))
        ..write(AnsiControl.clear_line);

      expect(output.toString(), '\r\x1b[2A\x1b[2K');
    });
  });
}
