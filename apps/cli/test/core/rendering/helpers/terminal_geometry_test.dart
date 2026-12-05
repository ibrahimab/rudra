import 'package:rudra_cli/src/core/rendering/helpers/terminal_geometry.dart';
import 'package:test/test.dart';

/// Verifies dimensions, value equality and rejection of invalid terminal
/// extents.
void main() {
  group('TerminalGeometry', () {
    test('retains named terminal dimensions', () {
      final geometry = TerminalGeometry(columns: 80, rows: 24);

      expect(geometry.columns, 80);
      expect(geometry.rows, 24);
    });

    test('compares dimensions by value rather than identity', () {
      final first = TerminalGeometry(columns: 80, rows: 24);
      final second = TerminalGeometry(columns: 80, rows: 24);

      expect(first, equals(second));
      expect(first.hashCode, second.hashCode);

      expect(first, isNot(TerminalGeometry(columns: 81, rows: 24)));

      expect(first, isNot(TerminalGeometry(columns: 80, rows: 25)));
    });

    test('supports zero dimensions', () {
      final geometry = TerminalGeometry(columns: 0, rows: 0);

      expect(geometry.columns, 0);
      expect(geometry.rows, 0);
    });

    test('rejects negative dimensions', () {
      expect(
        () => TerminalGeometry(columns: -1, rows: 24),
        throwsArgumentError,
      );

      expect(
        () => TerminalGeometry(columns: 80, rows: -1),
        throwsArgumentError,
      );
    });
  });
}
