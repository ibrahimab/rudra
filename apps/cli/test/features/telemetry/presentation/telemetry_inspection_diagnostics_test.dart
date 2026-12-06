import 'package:rudra_cli/src/core/rendering/helpers/terminal_geometry.dart';
import 'package:rudra_cli/src/core/rendering/widgets/terminal_widget.dart';
import 'package:rudra_cli/src/features/telemetry/presentation/bare_telemetry_renderer.dart';
import 'package:rudra_cli/src/features/telemetry/presentation/telemetry_presenter.dart';
import 'package:rudra_cli/src/features/telemetry/presentation/widgets/telemetry_widget.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

/// Verifies human-readable diagnostic explanations, presentation bounds,
/// stable live rendering and terminal output isolation.
void main() {
  group('Inspection diagnostic presentation', () {
    test('reserves diagnostic rows before issues occur', () {
      final widget = _widget(const []);

      final lines = widget
          .build(TerminalConstraints(columns: 80))
          .map((line) => line.text)
          .toList();

      expect(widget.height, 23);
      expect(lines.length, 23);
      expect(lines, contains('INSPECTION ISSUE BREAKDOWN'));
      expect(lines, contains('No inspection issues observed.'));
    });

    test('explains permission denials using the failed operation', () {
      final widget = _widget([
        _group(
          operation: TargetInspectionOperation.openTraversalDirectory,
          count: 492,
          paths: ['/private/first', '/private/second', '/private/third'],
        ),
      ]);

      final lines = widget
          .build(TerminalConstraints(columns: 80))
          .map((line) => line.text)
          .toList();

      expect(lines, contains('Permission denied (492)'));

      expect(lines, contains('  Could not traverse (492): /private/first'));

      expect(lines, contains('    /private/second'));
      expect(lines, contains('    /private/third'));
      expect(lines, contains('… 489 additional entries'));
      expect(widget.height, 23);
    });

    test('prioritizes directory denials and preserves operation counts', () {
      final widget = _widget([
        _group(count: 2, paths: ['/inaccessible/file']),
        _group(
          operation: TargetInspectionOperation.openTraversalDirectory,
          count: 4,
          paths: ['/private/directory'],
        ),
      ]);

      final lines = widget
          .build(TerminalConstraints(columns: 80))
          .map((line) => line.text)
          .toList();

      final directory = lines.indexOf(
        '  Could not traverse (4): /private/directory',
      );

      final entry = lines.indexOf(
        '  Could not inspect (2): /inaccessible/file',
      );

      expect(lines, contains('Permission denied (6)'));

      expect(directory, greaterThanOrEqualTo(0));
      expect(entry, greaterThan(directory));

      expect(lines, contains('… 4 additional entries'));
    });

    test('uses singular wording for one missing entry', () {
      final widget = _widget([
        _group(code: TargetInspectionErrorCode.notFound, paths: ['/missing']),
      ]);

      final lines = widget
          .build(TerminalConstraints(columns: 80))
          .map((line) => line.text)
          .toList();

      expect(lines, contains('Entry not found (1)'));
      expect(lines, contains('  Could not inspect: /missing'));

      expect(lines.any((line) => line.contains('additional entr')), isFalse);
    });

    test('uses plural wording and representative missing paths', () {
      final widget = _widget([
        _group(
          code: TargetInspectionErrorCode.notFound,
          count: 3,
          paths: ['/missing-a', '/missing-b'],
        ),
      ]);

      final lines = widget
          .build(TerminalConstraints(columns: 80))
          .map((line) => line.text)
          .toList();

      expect(lines, contains('Entries not found (3)'));

      expect(
        lines,
        contains('  Missing entries (could not inspect: 3): /missing-a'),
      );

      expect(lines, contains('    /missing-b'));
      expect(lines, contains('… 1 additional entry'));
    });

    test('bounds multiple categories and reports omitted observations', () {
      final widget = _widget([
        _group(
          operation: TargetInspectionOperation.openTraversalDirectory,
          count: 10,
          paths: ['/private-a', '/private-b', '/private-c'],
        ),
        _group(
          code: TargetInspectionErrorCode.notFound,
          count: 2,
          paths: ['/missing-a', '/missing-b'],
        ),
        _group(
          code: TargetInspectionErrorCode.ioFailure,
          count: 4,
          paths: ['/unavailable'],
        ),
      ]);

      final lines = widget
          .build(TerminalConstraints(columns: 80))
          .map((line) => line.text)
          .toList();

      expect(widget.height, 23);
      expect(lines.length, 23);

      expect(lines, contains('Permission denied (10)'));
      expect(lines, contains('Entries not found (2)'));

      // Two visible categories receive three rows each.
      // Four samples fit; the other twelve observations remain omitted.
      expect(lines, contains('… 12 additional entries'));

      expect(lines, isNot(contains('Filesystem I/O failure (4)')));
    });
  });

  group('Inspection diagnostic rendering', () {
    test('first inspection issue preserves active redraw ownership', () {
      final output = StringBuffer();

      final renderer = BareTelemetryRenderer(
        output: output,
        terminal_geometry: () => TerminalGeometry(columns: 100, rows: 24),
      );

      addTearDown(renderer.close);

      const presenter = TelemetryPresenter();

      renderer.render(
        presenter.present(_snapshot(const []), animation_phase: 0),
      );

      expect(output.toString(), contains('No inspection issues observed.'));

      output.clear();

      renderer.render(
        presenter.present(
          _snapshot([
            _group(paths: ['/private']),
          ]),
          animation_phase: 1,
        ),
      );

      final frame = output.toString();

      expect(frame, contains('\x1b[23A'));
      expect(frame, contains('Permission denied (1)'));
      expect(frame, contains('/private'));

      expect(frame, isNot(contains('No inspection issues observed.')));
    });

    test('sanitizes untrusted diagnostic paths and messages', () {
      final output = StringBuffer();

      final renderer = BareTelemetryRenderer(
        output: output,
        terminal_geometry: () => TerminalGeometry(columns: 120, rows: 24),
      );

      addTearDown(renderer.close);

      renderer.render(
        const TelemetryPresenter().present(
          _snapshot([
            _group(
              paths: ['/private\x1b[99m\nname'],
              message: 'Failure\x1b[88m\nmessage',
            ),
          ]),
          animation_phase: 1,
        ),
      );

      final frame = output.toString();

      expect(frame, isNot(contains('\x1b[99m')));
      expect(frame, isNot(contains('\x1b[88m')));

      expect(frame, contains('/private?[99m?name'));
      expect(frame, contains('Failure?[88m?message'));
    });

    test('permanent telemetry summary excludes the live diagnostic area', () {
      final output = StringBuffer();

      final renderer = BareTelemetryRenderer(output: output);

      addTearDown(renderer.close);

      renderer.render(
        const TelemetryPresenter().present(
          _snapshot([
            _group(paths: ['/private']),
          ], status: ExecutionTelemetryStatus.completed),
          animation_phase: 0,
        ),
      );

      final summary = output.toString();

      expect(summary, contains('Status: COMPLETED'));
      expect(summary, contains('Inspection issues: 1'));

      expect(summary, isNot(contains('INSPECTION ISSUE BREAKDOWN')));

      expect(summary, isNot(contains('/private')));
      expect(summary, isNot(contains('\x1b')));
    });
  });
}

/// Creates a valid diagnostic group with configurable representative
/// paths, operation, category and observation count.
TelemetryInspectionIssueGroup _group({
  TargetInspectionErrorCode code = TargetInspectionErrorCode.permissionDenied,
  TargetInspectionOperation operation = TargetInspectionOperation.inspect,
  int count = 1,
  required List<String> paths,
  String message = 'Injected inspection failure.',
}) {
  return TelemetryInspectionIssueGroup(
    code: code,
    operation: operation,
    count: count,
    samples: paths.map(
      (path) => InspectionIssue(
        code: code,
        operation: operation,
        path: TargetPath(path),
        message: message,
      ),
    ),
  );
}

/// Composes an active telemetry widget for the supplied diagnostic groups.
TelemetryWidget _widget(List<TelemetryInspectionIssueGroup> groups) {
  return TelemetryWidget(
    const TelemetryPresenter().present(_snapshot(groups), animation_phase: 0),
  );
}

/// Creates a valid snapshot with the supplied diagnostic groups.
///
/// The inspection issue total is derived from the exact group counts
/// rather than the number of retained samples.
ExecutionTelemetrySnapshot _snapshot(
  List<TelemetryInspectionIssueGroup> groups, {
  ExecutionTelemetryStatus status = ExecutionTelemetryStatus.active,
}) {
  return ExecutionTelemetrySnapshot(
    execution_id: 1,
    status: status,
    regular_files: 1,
    directories: 0,
    other_entries: 0,
    inspection_issues: groups.fold<int>(
      0,
      (count, group) => count + group.count,
    ),
    inspection_issue_groups: groups,
    logical_bytes: 0,
    missing_logical_sizes: 0,
    elapsed: const Duration(seconds: 1),
    sample_elapsed: const Duration(seconds: 1),
    sample_observations: 1,
    latest_path: TargetPath('/workspace/file'),
  );
}
