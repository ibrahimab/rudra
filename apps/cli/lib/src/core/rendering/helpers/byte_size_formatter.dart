/// Formats byte counts using human-readable binary storage units.
///
/// This capability performs no terminal I/O and does not depend on
/// any concrete rendering backend.
///
/// Example:
/// ```dart
/// import 'package:rudra_cli/src/core/rendering/helpers/byte_size_formatter.dart';
///
/// void main() {
///   assert(ByteSizeFormatter.format(512) == '512 B'); // expected: true
///   assert(ByteSizeFormatter.format(1024) == '1.00 KiB'); // expected: true
///   assert(ByteSizeFormatter.format(1048576) == '1.00 MiB'); // expected: true
///   assert(ByteSizeFormatter.format(null) == 'unknown'); // expected: true
/// }
/// ```
abstract final class ByteSizeFormatter {
  /// Number of bytes represented by one binary unit step.
  static const _unit_size = 1024;

  /// Supported units in ascending binary magnitude.
  static const _size_units = ['B', 'KiB', 'MiB', 'GiB', 'TiB', 'PiB', 'EiB'];

  /// Number of decimal places used for scaled storage units.
  static const _scaled_precision = 2;

  /// Converts [bytes] into a human-readable binary storage size.
  ///
  /// Returns `unknown` when the observed size is unavailable.
  /// Byte values are rendered without decimal places.
  /// Scaled units are rendered with two decimal places.
  ///
  /// Throws [ArgumentError] for negative byte counts.
  static String format(int? bytes) {
    // An unavailable size must remain distinguishable from a known
    // zero-byte measurement.
    if (bytes == null) {
      return 'unknown';
    }

    if (bytes < 0) {
      throw ArgumentError.value(
        bytes,
        'bytes',
        'File size must not be negative.',
      );
    }

    var value = bytes.toDouble();
    var unit = 0;

    // Scale through binary units until the value fits its current
    // magnitude or the largest supported unit has been reached.
    while (value >= _unit_size && unit < _size_units.length - 1) {
      value /= _unit_size;
      unit++;
    }

    final precision = unit == 0 ? 0 : _scaled_precision;

    return '${value.toStringAsFixed(precision)} ${_size_units[unit]}';
  }
}
