import 'package:rudra_cli/src/core/rendering/bare/inline_terminal_region.dart';
import 'package:rudra_cli/src/core/rendering/widgets/terminal_label.dart';
import 'package:rudra_cli/src/core/rendering/widgets/terminal_widget.dart';
import 'package:rudra_cli/src/features/telemetry/presentation/bare_telemetry_renderer.dart';
import 'package:rudra_cli/src/features/telemetry/presentation/telemetry_presenter.dart';
import 'package:rudra_cli/src/features/telemetry/presentation/widgets/indeterminate_activity_widget.dart';
import 'package:rudra_cli/src/core/rendering/helpers/terminal_geometry.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

/// Checks active and terminal presentation output for interactive and
/// redirected destinations.
void main() {
  group('Indeterminate activity widget', () {
    test('moves a constant-width segment in both directions', () {
      String frame(int phase) {
        return IndeterminateActivityWidget(phase: phase)
            .build(TerminalConstraints(columns: 10))
            .single
            .text;
      }

      expect(frame(0), '[==------]');
      expect(frame(1), '[-==-----]');
      expect(frame(6), '[------==]');
      expect(frame(7), '[-----==-]');
      expect(frame(12), frame(0));
    });

    test('respects narrow terminal widths', () {
      for (var width = 0; width < 40; width++) {
        final widget = IndeterminateActivityWidget(phase: 100);

        final line = widget.build(TerminalConstraints(columns: width)).single;

        expect(line.text.length, lessThanOrEqualTo(width));
        expect(widget.height, 1);
      }
    });
  });

  group('Inline terminal region', () {
    test('redraws its own rows without clearing the complete screen', () {
      final output = StringBuffer();

      final region = InlineTerminalRegion(
        output: output,
        geometry: () => TerminalGeometry(columns: 80, rows: 24),
      );

      expect(region.render(const TerminalLabel('First')), isTrue);

      output.clear();

      expect(region.render(const TerminalLabel('Second')), isTrue);

      expect(output.toString(), contains('\x1b[1A'));
      expect(output.toString(), contains('\x1b[2K'));
      expect(output.toString(), contains('Second'));
      expect(output.toString(), isNot(contains('\x1b[2J')));

      region.clear();

      output.clear();

      region.clear();

      expect(output.toString(), isEmpty);
    });

    test('abandons cursor-relative redraw after terminal resizing', () {
      final output = StringBuffer();

      var geometry = TerminalGeometry(columns: 80, rows: 24);

      final region = InlineTerminalRegion(
        output: output,
        geometry: () => geometry,
      );

      region.render(const TerminalLabel('Initial'));

      output.clear();

      geometry = TerminalGeometry(columns: 40, rows: 24);

      expect(region.render(const TerminalLabel('Resized')), isFalse);

      expect(region.is_available, isFalse);

      region.clear();

      expect(output.toString(), isEmpty);
    });

    test('rejects insufficient terminal height', () {
      final output = StringBuffer();

      final region = InlineTerminalRegion(
        output: output,
        geometry: () => TerminalGeometry(columns: 80, rows: 1),
      );

      expect(region.render(const TerminalLabel('Unavailable')), isFalse);

      expect(output.toString(), isEmpty);
    });
  });

  group('Telemetry rendering', () {
    test('sanitizes untrusted live filesystem paths', () {
      final output = StringBuffer();

      final renderer = BareTelemetryRenderer(
        output: output,
        terminal_geometry: () => TerminalGeometry(columns: 100, rows: 30),
      );

      final presenter = TelemetryPresenter();

      renderer.render(
        presenter.present(
          _snapshot(
            status: ExecutionTelemetryStatus.active,
            path: '/workspace/file\x1b[99m\nname',
          ),
          animation_phase: 1,
        ),
      );

      expect(output.toString(), isNot(contains('\x1b[99m')));
      expect(output.toString(), contains('file?[99m?name'));
      expect(output.toString(), contains('Latest observed path'));

      renderer.close();
    });

    test('redirected output receives only a terminal summary', () {
      final output = StringBuffer();

      final renderer = BareTelemetryRenderer(output: output);

      final presenter = TelemetryPresenter();

      for (var phase = 0; phase < 20; phase++) {
        renderer.render(
          presenter.present(
            _snapshot(status: ExecutionTelemetryStatus.active),
            animation_phase: phase,
          ),
        );
      }

      expect(output.toString(), isEmpty);

      renderer.render(
        presenter.present(
          _snapshot(status: ExecutionTelemetryStatus.completed),
          animation_phase: 20,
        ),
      );

      final summary = output.toString();

      expect(summary, contains('EXECUTION TELEMETRY'));
      expect(summary, contains('Status: COMPLETED'));
      expect(summary, contains('Regular files: 1'));
      expect(summary, contains('Logical bytes observed: 4.00 KiB'));
      expect(summary, contains('Average observations/sec: 1'));
      expect(summary, isNot(contains('Latest observed path')));
      expect(summary, isNot(contains('\x1b')));

      renderer.close();
    });

    test('presents terminal failure without active animation', () {
      final output = StringBuffer();

      final renderer = BareTelemetryRenderer(output: output);

      renderer.render(
        TelemetryPresenter().present(
          _snapshot(status: ExecutionTelemetryStatus.failed),
          animation_phase: 5,
        ),
      );

      expect(output.toString(), contains('Status: FAILED'));
      expect(output.toString(), isNot(contains('Latest observed path')));

      renderer.close();
    });
  });
}

/// Creates a deterministic immutable telemetry snapshot.
///
/// [status] supplies the established execution outcome.
/// [path] optionally replaces the latest observed path.
ExecutionTelemetrySnapshot _snapshot({
  required ExecutionTelemetryStatus status,
  String path = '/workspace/file',
}) {
  return ExecutionTelemetrySnapshot(
    execution_id: 1,
    status: status,
    regular_files: 1,
    directories: 0,
    other_entries: 0,
    inspection_issues: 0,
    logical_bytes: 4096,
    missing_logical_sizes: 0,
    elapsed: const Duration(seconds: 1),
    sample_elapsed: const Duration(seconds: 1),
    sample_observations: 1,
    latest_path: TargetPath(path),
  );
}
