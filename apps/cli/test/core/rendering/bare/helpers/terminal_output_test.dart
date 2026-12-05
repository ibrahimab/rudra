import 'package:test/test.dart';

import 'package:rudra_cli/src/core/rendering/bare/helpers/terminal_output.dart';

/// Verifies reusable development terminal presentation.
void main() {
  group('TerminalOutput', () {
    late StringBuffer sink;
    late TerminalOutput output;

    setUp(() {
      sink = StringBuffer();
      output = TerminalOutput(sink: sink);
    });

    test('disables ANSI styling for non-terminal destinations', () {
      expect(output.supports_ansi, isFalse);

      expect(output.color('Success', TerminalOutput.green), 'Success');
    });

    test('supports explicitly enabled ANSI styling', () {
      final styled = TerminalOutput(sink: sink, supports_ansi: true);

      expect(
        styled.color('Success', TerminalOutput.green),
        '${TerminalOutput.green}Success${TerminalOutput.reset}',
      );
    });

    test('supports combined ANSI styles', () {
      final styled = TerminalOutput(sink: sink, supports_ansi: true);

      expect(
        styled.color('Success', TerminalOutput.bold + TerminalOutput.green),
        '${TerminalOutput.bold}${TerminalOutput.green}'
        'Success${TerminalOutput.reset}',
      );
    });

    test('does not emit escape sequences for empty styles', () {
      final styled = TerminalOutput(sink: sink, supports_ansi: true);

      expect(styled.color('Example', ''), 'Example');
    });

    test('writes uppercase section headings with spacing', () {
      output.heading('Traversal result');

      expect(sink.toString(), '\nTRAVERSAL RESULT\n\n');
    });

    test('aligns property labels and values', () {
      output.field('Status', 'Passed');

      expect(sink.toString(), '  ${'Status'.padRight(24)}Passed\n');
    });

    test('supports custom property alignment', () {
      output.field('Status', 'Passed', '', 12);

      expect(sink.toString(), '  ${'Status'.padRight(12)}Passed\n');
    });

    test('represents unavailable property values as unknown', () {
      output.field('Identity', null);

      expect(sink.toString(), '  ${'Identity'.padRight(24)}unknown\n');
    });

    test('escapes terminal control characters', () {
      expect(output.safe('example\nfile.txt'), r'example\x0afile.txt');

      expect(output.safe('\x1b[31m'), r'\x1b[31m');

      expect(output.safe('example\tfile.txt'), r'example\x09file.txt');
    });

    test('preserves ordinary Unicode text', () {
      expect(output.safe('日本語 → example.txt'), '日本語 → example.txt');
    });

    test('escapes untrusted property values', () {
      output.field('Name', 'example\nfile.txt');

      expect(sink.toString(), '  ${'Name'.padRight(24)}example\\x0afile.txt\n');
    });

    test('formats binary file sizes', () {
      expect(output.format_size(0), '0 B');
      expect(output.format_size(512), '512 B');
      expect(output.format_size(1023), '1023 B');
      expect(output.format_size(1024), '1.00 KiB');
      expect(output.format_size(1536), '1.50 KiB');
      expect(output.format_size(1048576), '1.00 MiB');
      expect(output.format_size(1073741824), '1.00 GiB');
      expect(output.format_size(1099511627776), '1.00 TiB');
    });

    test('preserves unavailable file sizes', () {
      expect(output.format_size(null), 'unknown');
    });

    test('rejects negative file sizes', () {
      expect(() => output.format_size(-1), throwsArgumentError);
    });
  });
}
