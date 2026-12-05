import 'package:rudra_cli/src/core/rendering/bare/inline_terminal_region.dart';
import 'package:rudra_cli/src/core/rendering/helpers/terminal_geometry.dart';
import 'package:rudra_cli/src/core/rendering/widgets/terminal_column.dart';
import 'package:rudra_cli/src/core/rendering/widgets/terminal_label.dart';
import 'package:test/test.dart';

/// Exercises redraw ownership, geometry invalidation and write failures using
/// captured terminal output.
void main() {
  group('InlineTerminalRegion ownership', () {
    test('requires a usable column after the reserved column', () {
      final output = StringBuffer();

      final region = InlineTerminalRegion(
        output: output,
        geometry: () => TerminalGeometry(columns: 1, rows: 24),
      );

      expect(region.render(const TerminalLabel('Unavailable')), isFalse);

      expect(output.toString(), isEmpty);
      expect(region.is_available, isFalse);
    });

    test('requires a cursor row below the complete frame', () {
      final output = StringBuffer();

      final region = InlineTerminalRegion(
        output: output,
        geometry: () => TerminalGeometry(columns: 80, rows: 2),
      );

      final widget = TerminalColumn(
        children: [
          const TerminalLabel('First row'),
          const TerminalLabel('Second row'),
        ],
      );

      expect(region.render(widget), isFalse);
      expect(output.toString(), isEmpty);
    });

    test('accepts the minimum dimensions for a one-row widget', () {
      final output = StringBuffer();

      final region = InlineTerminalRegion(
        output: output,
        geometry: () => TerminalGeometry(columns: 2, rows: 2),
      );

      expect(region.render(const TerminalLabel('A')), isTrue);

      expect(output.toString(), contains('A'));
    });

    test('equivalent geometry instances permit redraw', () {
      final output = StringBuffer();

      final region = InlineTerminalRegion(
        output: output,
        geometry: () => TerminalGeometry(columns: 80, rows: 24),
      );

      region.render(const TerminalLabel('Initial'));

      output.clear();

      expect(region.render(const TerminalLabel('Replacement')), isTrue);

      expect(output.toString(), contains('\x1b[1A'));
      expect(output.toString(), contains('Replacement'));
    });

    test('abandons ownership when current geometry becomes unavailable', () {
      final output = StringBuffer();

      TerminalGeometry? geometry = TerminalGeometry(columns: 80, rows: 24);

      final region = InlineTerminalRegion(
        output: output,
        geometry: () => geometry,
      );

      region.render(const TerminalLabel('Initial'));

      output.clear();

      geometry = null;

      region.clear();

      expect(output.toString(), isEmpty);
      expect(region.is_available, isFalse);
    });

    test('abandons redraw when the owned region changes height', () {
      final output = StringBuffer();

      final region = InlineTerminalRegion(
        output: output,
        geometry: () => TerminalGeometry(columns: 80, rows: 24),
      );

      region.render(const TerminalLabel('Initial'));

      output.clear();

      final replacement = TerminalColumn(
        children: [const TerminalLabel('First'), const TerminalLabel('Second')],
      );

      expect(region.render(replacement), isFalse);
      expect(output.toString(), isEmpty);
      expect(region.is_available, isFalse);
    });

    test('explicit clearing permits a differently sized subsequent region', () {
      final output = StringBuffer();

      final region = InlineTerminalRegion(
        output: output,
        geometry: () => TerminalGeometry(columns: 80, rows: 24),
      );

      region.render(const TerminalLabel('Initial'));

      region.clear();

      output.clear();

      final replacement = TerminalColumn(
        children: [const TerminalLabel('First'), const TerminalLabel('Second')],
      );

      expect(region.render(replacement), isTrue);
      expect(output.toString(), contains('First'));
      expect(output.toString(), contains('Second'));
    });

    test('partial frame write failure abandons uncertain ownership', () {
      final output = _FailingSink();

      final region = InlineTerminalRegion(
        output: output,
        geometry: () => TerminalGeometry(columns: 80, rows: 24),
      );

      region.render(const TerminalLabel('Initial'));

      output.buffer.clear();

      output.fail_next = true;

      expect(
        () => region.render(const TerminalLabel('Replacement')),
        throwsA(same(output.failure)),
      );

      expect(region.is_available, isFalse);

      final partial_output = output.buffer.toString();

      region.clear();

      // Cleanup must not attempt cursor movement after a partial
      // write made the previous physical extent uncertain.
      expect(output.buffer.toString(), partial_output);
    });

    test('partial erasure failure cannot trigger repeated erasure', () {
      final output = _FailingSink();

      final region = InlineTerminalRegion(
        output: output,
        geometry: () => TerminalGeometry(columns: 80, rows: 24),
      );

      region.render(const TerminalLabel('Initial'));

      output.buffer.clear();

      output.fail_next = true;

      expect(region.clear, throwsA(same(output.failure)));
      expect(region.is_available, isFalse);

      final partial_output = output.buffer.toString();

      region.clear();

      expect(output.buffer.toString(), partial_output);
    });
  });
}

/// Instrumented output destination supporting partial write failure.
final class _FailingSink implements StringSink {
  /// Successfully written fixture output.
  final StringBuffer buffer = StringBuffer();

  /// Failure propagated after an injected partial write.
  final StateError failure = StateError('Injected partial terminal write.');

  /// Whether the next write must partially succeed and then fail.
  bool fail_next = false;

  /// Writes [object] or simulates a partial terminal write failure.
  @override
  void write(Object? object) {
    if (fail_next) {
      fail_next = false;

      buffer.write('partial');

      throw failure;
    }

    buffer.write(object);
  }

  /// Writes [objects] separated by [separator].
  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) {
    write(objects.join(separator));
  }

  /// Writes the character represented by [char_code].
  @override
  void writeCharCode(int char_code) {
    write(String.fromCharCode(char_code));
  }

  /// Writes [object] followed by a newline.
  @override
  void writeln([Object? object = '']) {
    write('$object\n');
  }
}
