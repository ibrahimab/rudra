import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:rudra_target_inspection/rudra_target_inspection.dart';

import '../../../core/cli/rudra_exit_code.dart';
import '../../../core/rendering/bare/helpers/terminal_output.dart';

import '../storage/measured_telemetry_storage.dart';

/// Demonstrates telemetry collection during filesystem traversal.
///
/// Uses the public publication, collection and reporting capabilities
/// without requiring host connectivity.
///
/// Example:
/// ```sh
/// ./rudra playground telemetry /absolute/path
/// ```
final class TelemetryCommand extends Command<int> {
  /// Canonical name within the playground command group.
  static const command_name = 'telemetry';

  /// Creates an experiment using [sink] for formatted output.
  TelemetryCommand(StringSink sink) : _sink = sink;

  /// Borrowed output destination.
  final StringSink _sink;

  @override
  String get name => command_name;

  @override
  String get description => 'Experiment with filesystem telemetry collection.';

  @override
  String get invocation => 'rudra playground telemetry /absolute/path';

  /// Traverses the requested scope and renders its telemetry capture.
  ///
  /// Returns a typed exit status reflecting traversal coverage
  /// and telemetry capture integrity.
  @override
  Future<int> run() async {
    final arguments = argResults!.rest;

    if (arguments.length != 1) {
      usageException('Supply exactly one absolute filesystem path.');
    }

    final TargetPath base;

    try {
      base = TargetPath(arguments.single);

      const PosixTargetPathSemantics().components(base);
    } on ArgumentError {
      usageException('Supply a valid absolute filesystem path.');
    }

    final output = TerminalOutput(sink: _sink);

    if (!Platform.isMacOS) {
      output.writeln('This native playground currently requires macOS.');

      return RudraExitCode.configuration_error.value;
    }

    final filesystem = FilesystemCapabilities(target: MacOsTargetTraversal());

    final scope = filesystem.tree_shaking.shake(
      filesystem.scope.entire(base: base),
    );

    final events = EventRegistry();

    final registration = TelemetryRegistration();

    register_filesystem_telemetry(registration);
    register_scan_telemetry(registration);

    final telemetry = Telemetry(events: events, registration: registration);

    try {
      const reporter_capacity = 16;
      const storage_capacity = 4;

      final storage = MeasuredTelemetryStorage(
        MemoryTelemetryStorage(storage_capacity),
      );

      final reporter = telemetry.reporter(
        capacity: reporter_capacity,
        storage: (_, _, _) => storage,
      );

      output.heading('Telemetry experiment');
      output.field('Requested base', base.value);
      output.field('Capture capacity', reporter.capacity);

      final stopwatch = Stopwatch()..start();

      final traversal = await filesystem.traversal.traverse(
        scope: scope,
        events: events,
        on_observation: (_) {},
      );

      stopwatch.stop();

      output.heading('Traversal result');
      output.field('Status', traversal.status.name);
      output.field('Observed entries', traversal.coverage.observed_entries);
      output.field('Inspection issues', traversal.coverage.issue_count);
      output.field('Execution time', '${stopwatch.elapsedMilliseconds} ms');

      output.writeln();
      output.writeln('Finalizing telemetry capture...');

      final report = await reporter.report();

      _print_report(output, report);

      output.heading('Storage measurements');

      output.field('Reporter capacity', reporter_capacity);
      output.field('Storage capacity', storage_capacity);
      output.field('Append attempts', storage.append_attempts);
      output.field('Accepted records', storage.accepted_records);

      return traversal.coverage.is_complete && report.is_complete
          ? RudraExitCode.success.value
          : RudraExitCode.inspection_incomplete.value;
    } finally {
      events.retire();

      await telemetry.dispose();
      await events.done;
    }
  }

  /// Renders the captured [report] using [output].
  ///
  /// Preserves the original ordering of collected telemetry records
  /// and displays capture integrity independently of traversal coverage.
  void _print_report(TerminalOutput output, TelemetryReport report) {
    output.heading('Telemetry report');

    output.field('Capture ID', report.id);
    output.field('Started at', report.started_at);
    output.field('Ended at', report.ended_at);
    output.field('Records', report.entries.length);

    output.field(
      'Integrity',
      report.is_complete ? 'COMPLETE' : 'INCOMPLETE',
      report.is_complete ? TerminalOutput.green : TerminalOutput.red,
    );

    for (final failure in report.failures) {
      output.field('Capture failure', failure.name, TerminalOutput.red);
    }

    output.heading('Captured records');

    for (final captured in report.entries) {
      final record = captured.record;

      final description = switch (record) {
        TelemetryFilesystemEntry(:final entry) =>
          '${entry.kind.name} ${entry.path.value}',

        TelemetryInspectionIssue(:final issue) =>
          '${issue.code.name} ${issue.path.value}',

        TelemetryTraversalResult(:final status, :final complete) =>
          '${status.name}, coverage complete: $complete',

        _ => record.toString(),
      };

      output.field(record.runtimeType.toString(), description, '', 32);
    }
  }
}
