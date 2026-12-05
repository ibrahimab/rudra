/// Immutable dimensions of an observed terminal display.
///
/// Geometry describes available rows and columns, not cursor position
/// or ownership of previously rendered terminal content.
///
/// Zero dimensions are representable but cannot accommodate a nonempty
/// rendering region. Negative dimensions are invalid.
///
/// Example:
/// ```dart
/// import 'package:rudra_cli/src/core/rendering/helpers/terminal_geometry.dart';
///
/// void main() {
///   final geometry = TerminalGeometry(columns: 80, rows: 24); // returns: TerminalGeometry
///
///   assert(geometry.columns == 80); // expected: true
///   assert(geometry.rows == 24); // expected: true
///
///   assert(geometry == TerminalGeometry(columns: 80, rows: 24)); // expected: true
/// }
/// ```
final class TerminalGeometry {
  /// Creates immutable terminal dimensions.
  ///
  /// [columns] specifies the available horizontal character cells.
  /// [rows] specifies the available vertical character cells.
  ///
  /// Throws [ArgumentError] for negative dimensions.
  TerminalGeometry({required this.columns, required this.rows}) {
    if (columns < 0) {
      throw ArgumentError.value(columns, 'columns');
    }

    if (rows < 0) {
      throw ArgumentError.value(rows, 'rows');
    }
  }

  /// Number of horizontal terminal character cells.
  final int columns;

  /// Number of vertical terminal character cells.
  final int rows;

  /// Determines whether [other] represents the same terminal dimensions.
  ///
  /// Equality does not imply identical cursor position or physical
  /// terminal layout.
  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is TerminalGeometry &&
            other.columns == columns &&
            other.rows == rows);
  }

  /// Hash derived from both terminal dimensions.
  @override
  int get hashCode => Object.hash(columns, rows);
}
