import 'package:rudra_cli/src/core/rendering/helpers/byte_size_formatter.dart';
import 'package:test/test.dart';

/// Verifies binary units and the distinction between absent size and zero bytes.
void main() {
  group('ByteSizeFormatter', () {
    test('distinguishes unavailable sizes from zero bytes', () {
      expect(ByteSizeFormatter.format(null), 'unknown');
      expect(ByteSizeFormatter.format(0), '0 B');
    });

    test('preserves unscaled byte values', () {
      expect(ByteSizeFormatter.format(512), '512 B');
      expect(ByteSizeFormatter.format(1023), '1023 B');
    });

    test('uses binary storage units', () {
      expect(ByteSizeFormatter.format(1024), '1.00 KiB');
      expect(ByteSizeFormatter.format(1536), '1.50 KiB');
      expect(ByteSizeFormatter.format(1048576), '1.00 MiB');
      expect(ByteSizeFormatter.format(1073741824), '1.00 GiB');
    });

    test('rejects negative byte counts', () {
      expect(() => ByteSizeFormatter.format(-1), throwsArgumentError);
    });
  });
}
