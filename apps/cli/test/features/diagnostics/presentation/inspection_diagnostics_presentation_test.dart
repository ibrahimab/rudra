import 'dart:async';

import 'package:rudra_cli/src/core/rendering/helpers/terminal_geometry.dart';
import 'package:rudra_cli/src/core/rendering/renderer.dart';
import 'package:rudra_cli/src/features/diagnostics/presentation/inspection_diagnostics_presenter.dart';
import 'package:rudra_cli/src/features/telemetry/presentation/bare_telemetry_renderer.dart';
import 'package:rudra_cli/src/features/telemetry/presentation/telemetry_presentation.dart';
import 'package:rudra_cli/src/features/telemetry/presentation/telemetry_presenter.dart';
import 'package:rudra_cli/src/features/telemetry/presentation/telemetry_view_model.dart';
import 'package:rudra_cli/src/features/telemetry/presentation/widgets/telemetry_widget.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

const _presenter = TelemetryPresenter(
  diagnostic_path_semantics: PosixTargetPathSemantics(),
);

/// Verifies bounded diagnostic presentation and correlated terminal state.
void main() {
  group('Diagnostic presentation', () {
    test('separates operation totals from individual path counts', () {
      final lines = _lines([
        _record('/home/Pictures/Photo Booth/A', count: 10),
        _record('/home/Pictures/Photo Booth/B', count: 10),
        _record('/home/Downloads/A', count: 7),
        _record('/home/Downloads/B', count: 5),
      ]);
      expect(lines, contains('Permission denied (32)'));
      final index = lines.indexOf('  Could not traverse (32):');
      expect(index, greaterThanOrEqualTo(0));
      expect(lines.sublist(index + 1, index + 5), [
        '    10  /home/Pictures/Photo Booth/A',
        '    10  /home/Pictures/Photo Booth/B',
        '    7  /home/Downloads/A',
        '    5  /home/Downloads/B',
      ]);
      expect(lines.any((line) => line.contains('additional fail')), isFalse);
    });

    test('preserves exact paths and separates operation counts', () {
      final lines = _lines([
        _record('/home/Pictures/private', count: 4),
        _record(
          '/home/Downloads/file',
          count: 2,
          operation: TargetInspectionOperation.inspect,
        ),
      ]);
      final directory = lines.indexOf('  Could not traverse (4):');
      final entry = lines.indexOf('  Could not inspect (2):');
      expect(directory, greaterThanOrEqualTo(0));
      expect(entry, greaterThan(directory));
      expect(lines[directory + 1], '    4  /home/Pictures/private');
      expect(lines[entry + 1], '    2  /home/Downloads/file');
    });

    test('uses singular and plural missing-entry wording', () {
      final one = _lines([
        _record(
          '/home/Downloads/A',
          code: TargetInspectionErrorCode.notFound,
          operation: TargetInspectionOperation.inspect,
        ),
      ]);
      expect(one, contains('Entry not found (1)'));
      expect(one, contains('  Could not inspect (1):'));
      final several = _lines([
        _record(
          '/home/Downloads/A',
          code: TargetInspectionErrorCode.notFound,
          operation: TargetInspectionOperation.inspect,
        ),
        _record(
          '/home/Downloads/B',
          count: 2,
          code: TargetInspectionErrorCode.notFound,
          operation: TargetInspectionOperation.inspect,
        ),
      ]);
      expect(several, contains('Entries not found (3)'));
      expect(several, contains('  Missing entries (could not inspect: 3):'));
      expect(several, contains('    2  /home/Downloads/B'));
      expect(several, contains('    1  /home/Downloads/A'));
    });

    test('overflow counts omitted occurrences, not omitted path rows', () {
      final lines = _lines([
        _record('/home/Pictures/private', count: 10),
        _record('/home/Documents/private', count: 3),
        _record('/home/Downloads/A', code: TargetInspectionErrorCode.notFound),
        _record('/home/Downloads/B', code: TargetInspectionErrorCode.notFound),
        _record(
          '/home/unavailable',
          count: 4,
          code: TargetInspectionErrorCode.ioFailure,
        ),
      ]);
      expect(lines.length, lessThanOrEqualTo(8));
      expect(lines, contains('Permission denied (13)'));
      expect(lines, contains('Entries not found (2)'));
      expect(lines, contains('    2  [descendants] /home/Downloads'));
      expect(lines, contains('… 7 additional failures'));
    });

    test('distinguishes direct and descendant failures in one path row', () {
      final lines = const InspectionDiagnosticsPresenter()
          .present(
            _diagnostics([
              _record('/home/repo', count: 2),
              _record('/home/repo/private', count: 3),
              _record('/home/isolated', count: 100),
            ]),
            path_semantics: const PosixTargetPathSemantics(),
            row_budget: 5,
          )
          .map((line) => line.text)
          .toList();

      expect(lines.length, 5);
      expect(lines, contains('Permission denied (105)'));
      expect(lines, contains('  Could not traverse (105):'));
      expect(lines, contains('    5  [2 direct, 3 descendants] /home/repo'));
      expect(lines, contains('… 100 additional failures'));
    });

    test('rejects a row budget too small for a complete diagnostic group', () {
      expect(
        () => const InspectionDiagnosticsPresenter().present(
          _diagnostics(const []),
          path_semantics: const PosixTargetPathSemantics(),
          row_budget: 4,
        ),
        throwsArgumentError,
      );
    });
  });

  group('Combined execution presentation', () {
    test('distinguishes unavailable and empty diagnostics at fixed height', () {
      final unavailable = _presenter.present(_telemetry(), animation_phase: 0);
      final empty = _presenter.present(
        _telemetry(),
        animation_phase: 0,
        diagnostics: _diagnostics(const []),
      );
      expect(
        unavailable.inspection_diagnostics.map((line) => line.text),
        contains('Inspection diagnostics unavailable.'),
      );
      expect(
        empty.inspection_diagnostics.map((line) => line.text),
        contains('No inspection issues observed.'),
      );
      expect(TelemetryWidget(unavailable).height, 23);
      expect(TelemetryWidget(empty).height, 23);
    });

    test('uses the same diagnostic sample for live count and breakdown', () {
      final model = _presenter.present(
        _telemetry(inspection_issues: 10),
        diagnostics: _diagnostics([_record('/home/private', count: 32)]),
        animation_phase: 0,
      );
      expect(
        model.measurements.map((line) => line.text),
        contains('Inspection issues: 32'),
      );
      expect(
        model.inspection_diagnostics.map((line) => line.text),
        contains('Permission denied (32)'),
      );
    });

    test('preserves redraw ownership and sanitizes diagnostic evidence', () {
      final output = StringBuffer();
      final renderer = BareTelemetryRenderer(
        output: output,
        terminal_geometry: () => TerminalGeometry(columns: 120, rows: 24),
      );
      addTearDown(renderer.close);
      renderer.render(
        _presenter.present(
          _telemetry(),
          animation_phase: 0,
          diagnostics: _diagnostics(const []),
        ),
      );
      expect(output.toString(), contains('No inspection issues observed.'));
      output.clear();
      renderer.render(
        _presenter.present(
          _telemetry(inspection_issues: 1),
          animation_phase: 1,
          diagnostics: _diagnostics([
            _record(
              '/home/private\x1b[99m\nname',
              message: 'Failure\x1b[88m\nmessage',
            ),
          ]),
        ),
      );
      final frame = output.toString();
      expect(frame, contains('\x1b[23A'));
      expect(frame, contains('Permission denied (1)'));
      expect(frame, isNot(contains('\x1b[99m')));
      expect(frame, isNot(contains('\x1b[88m')));
      expect(frame, contains('/home/private?[99m?name'));
      expect(frame, contains('Failure?[88m?message'));
    });

    test('terminal summary excludes the reserved live diagnostic area', () {
      final output = StringBuffer();
      final renderer = BareTelemetryRenderer(output: output);
      addTearDown(renderer.close);
      renderer.render(
        _presenter.present(
          _telemetry(
            inspection_issues: 1,
            status: ExecutionTelemetryStatus.completed,
          ),
          animation_phase: 0,
          diagnostics: _diagnostics([_record('/home/private')], is_final: true),
        ),
      );
      expect(output.toString(), contains('Status: COMPLETED'));
      expect(output.toString(), contains('Inspection issues: 1'));
      expect(output.toString(), isNot(contains('INSPECTION ISSUE BREAKDOWN')));
      expect(output.toString(), isNot(contains('\x1b')));
    });

    test(
      'waits for finalized diagnostics before terminal acknowledgment',
      () async {
        final states = StreamController<RudraState>();
        final renderer = _RecordingRenderer();
        final presentation = TelemetryPresentation(
          renderer: renderer,
          presenter: _presenter,
          frame_interval: const Duration(days: 1),
        );
        addTearDown(() async {
          await presentation.close();
          await states.close();
        });
        final ready = presentation.start(states.stream);
        states.add(_state(null, null));
        await ready;
        final diagnostic = _diagnostics([_record('/home/private')]);
        states.add(_state(_telemetry(inspection_issues: 1), diagnostic));
        await _settle();
        expect(renderer.frames.last.is_active, isTrue);
        var acknowledged = false;
        final terminal = presentation.wait_for_terminal().then((_) {
          acknowledged = true;
        });
        final completed = _telemetry(
          inspection_issues: 1,
          status: ExecutionTelemetryStatus.completed,
        );
        states.add(_state(completed, diagnostic));
        await _settle();
        expect(acknowledged, isFalse);
        expect(renderer.frames.last.is_active, isTrue);
        states.add(
          _state(completed, _diagnostics(diagnostic.records, is_final: true)),
        );
        await terminal;
        expect(acknowledged, isTrue);
        expect(renderer.frames.last.status, 'COMPLETED');
      },
    );

    test('rejects inconsistent finalized diagnostic totals', () async {
      final states = StreamController<RudraState>();
      final presentation = TelemetryPresentation(
        renderer: _RecordingRenderer(),
        presenter: _presenter,
      );
      addTearDown(() async {
        await presentation.close();
        await states.close();
      });
      final ready = presentation.start(states.stream);
      states.add(_state(null, null));
      await ready;
      final failure = expectLater(
        presentation.wait_for_terminal(),
        throwsStateError,
      );
      states.add(
        _state(
          _telemetry(
            inspection_issues: 2,
            status: ExecutionTelemetryStatus.completed,
          ),
          _diagnostics([_record('/home/private')], is_final: true),
        ),
      );
      await failure;
    });
  });
}

/// Returns diagnostic lines for the fixture's path semantics and row budget.
List<String> _lines(Iterable<InspectionDiagnostic> records) =>
    const InspectionDiagnosticsPresenter()
        .present(
          _diagnostics(records),
          path_semantics: const PosixTargetPathSemantics(),
          row_budget: 8,
        )
        .map((line) => line.text)
        .toList();

/// Creates a retained aggregate for one affected path.
InspectionDiagnostic _record(
  String path, {
  int count = 1,
  TargetInspectionErrorCode code = TargetInspectionErrorCode.permissionDenied,
  TargetInspectionOperation operation =
      TargetInspectionOperation.openTraversalDirectory,
  String message = 'Permission denied.',
}) => InspectionDiagnostic(
  issue: InspectionIssue(
    code: code,
    operation: operation,
    path: TargetPath(path),
    message: message,
  ),
  count: count,
);

/// Creates diagnostic facts for the fixture's execution.
InspectionDiagnosticsSnapshot _diagnostics(
  Iterable<InspectionDiagnostic> records, {
  bool is_final = false,
}) => InspectionDiagnosticsSnapshot(
  execution_id: 1,
  base: TargetPath('/home'),
  is_final: is_final,
  records: records,
);

/// Creates independently sampled execution telemetry.
ExecutionTelemetrySnapshot _telemetry({
  int inspection_issues = 0,
  ExecutionTelemetryStatus status = ExecutionTelemetryStatus.active,
}) => ExecutionTelemetrySnapshot(
  execution_id: 1,
  status: status,
  regular_files: 1,
  directories: 0,
  other_entries: 0,
  inspection_issues: inspection_issues,
  logical_bytes: 0,
  missing_logical_sizes: 0,
  elapsed: const Duration(seconds: 1),
  sample_elapsed: const Duration(seconds: 1),
  sample_observations: 1,
  latest_path: TargetPath('/home/file'),
);

/// Composes the fixture's two independently owned state slices.
RudraState _state(
  ExecutionTelemetrySnapshot? telemetry,
  InspectionDiagnosticsSnapshot? diagnostics,
) => RudraState(
  required_slices: [TelemetryState.key, InspectionDiagnosticsState.key],
  slices: [
    StateSliceBinding(
      key: TelemetryState.key,
      value: TelemetryState(execution: telemetry),
    ),
    StateSliceBinding(
      key: InspectionDiagnosticsState.key,
      value: InspectionDiagnosticsState(execution: diagnostics),
    ),
  ],
);

/// Captures presentation frames without writing to the terminal.
final class _RecordingRenderer implements Renderer<TelemetryViewModel> {
  final List<TelemetryViewModel> frames = [];
  @override
  void render(TelemetryViewModel view_model) => frames.add(view_model);
}

/// Drains admitted observation and render microtasks.
Future<void> _settle() => Future<void>.delayed(Duration.zero);
