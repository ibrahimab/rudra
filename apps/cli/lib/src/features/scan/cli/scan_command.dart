import 'dart:async';
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:rudra_sdk/rudra_sdk.dart';

import '../../../core/cli/rudra_exit_code.dart';
import '../../../core/rendering/bare/helpers/terminal_output.dart';
import '../../../core/rendering/helpers/terminal_geometry.dart';
import '../../../core/rendering/helpers/terminal_text.dart';
import '../../explorer/terminal/explorer_terminal_host.dart';
import '../../telemetry/presentation/bare_telemetry_renderer.dart';
import '../../telemetry/presentation/telemetry_presenter.dart';
import '../presentation/scan_interaction.dart';
import '../presentation/scan_report_output.dart';

/// Scans an absolute target path through the authoritative host.
///
/// Renders independent coverage and analytical completeness. On an
/// interactive terminal the command can present a reusable pruning review
/// after explicit file selection. Redirected output only prints the report.
///
/// Example:
/// ```sh
/// ./rudra scan "$HOME"
/// ./rudra scan /absolute/path > scan.txt
/// ```
final class ScanCommand extends Command<int> {
  /// Creates a command borrowing connected SDK and terminal factories.
  ///
  /// [output] receives scan presentation and [error_output] receives
  /// command diagnostics. The invocation owner closes the SDK.
  /// [before_scan] optionally defers scanning at the user's request to set up
  /// access. [access_denied_hint] supplies guidance only after a typed denial.
  ScanCommand({
    required Future<RudraSdk> Function() connect,
    required this.output,
    required this.error_output,
    required this.create_terminal,
    this.before_scan,
    this.access_denied_hint,
  }) : _connect = connect;

  /// Supplies the authenticated SDK after valid command admission.
  final Future<RudraSdk> Function() _connect;

  /// Normal output and permanent execution transcript.
  final StringSink output;

  /// Safe command diagnostics.
  final StringSink error_output;

  /// Creates an invocation-owned terminal host for interactive results.
  final ExplorerTerminalHost? Function() create_terminal;

  /// Optional confirmation flow before the host begins traversal.
  final Future<bool> Function(TargetPath)? before_scan;

  /// Optional command or guidance for local filesystem access setup.
  final String? access_denied_hint;

  /// Registered product command name.
  static const command_name = 'scan';

  /// Canonical command invocation.
  @override
  String get name => command_name;

  /// Product command help.
  @override
  String get description =>
      'Scan an absolute path and inspect its largest files.';

  /// Expected invocation form.
  @override
  String get invocation => 'rudra scan /absolute/path';

  /// Admits, observes and presents the connected scan.
  ///
  /// Returns a typed CLI exit status. Usage errors and connection failures
  /// are handled by the enclosing CLI composition.
  @override
  Future<int> run() async {
    final arguments = argResults!.rest;
    if (arguments.length != 1) {
      usageException('Supply exactly one absolute directory or file path.');
    }
    final TargetPath root;
    try {
      root = TargetPath(arguments.single);
      if (root.value.length > 4096) throw ArgumentError('Path is too long.');
      const PosixTargetPathSemantics().components(root);
    } on ArgumentError {
      usageException('Supply a valid absolute filesystem path.');
    }

    final sdk = await _connect();
    final presenter = ScanReportOutput(output);
    try {
      if (await before_scan?.call(root) == true) {
        output.writeln(
          'Scan deferred. Run it again after setting up host access.',
        );
        return RudraExitCode.inspection_incomplete.value;
      }
      final result = await _scan(sdk.scans, root);
      final report = result.report;
      if (result.failure case final issue?) {
        final safe = TerminalOutput(sink: error_output, supports_ansi: false);
        safe.writeln(
          safe.safe(
            '${issue.code.name} at ${TerminalText.quote_path(issue.path.value)}. ${issue.message}',
          ),
        );
        if (issue.code == TargetInspectionErrorCode.permissionDenied) {
          _show_access_hint();
        }
        return RudraExitCode.inspection_incomplete.value;
      }
      if (report == null) return _scan_exit(result.status);

      presenter.report(report);
      if (report.coverage.issue_counts.containsKey(
        TargetInspectionErrorCode.permissionDenied,
      )) {
        _show_access_hint();
      }
      PruneExecution? execution;
      final terminal = report.largest_files.files.isEmpty
          ? null
          : create_terminal();
      if (terminal != null) {
        final interaction = ScanInteraction(
          terminal: terminal,
          pruning: sdk.pruning,
        );
        if (interaction.is_usable) execution = await interaction.run(report);
      }
      if (execution != null) {
        presenter.pruning(execution);
        if (execution.files.any(
          (file) => file.status != PruneFileStatus.removed,
        )) {
          return RudraExitCode.prune_incomplete.value;
        }
      }
      return report.coverage.is_complete && report.largest_files.is_complete
          ? RudraExitCode.success.value
          : RudraExitCode.inspection_incomplete.value;
    } catch (error) {
      final diagnostics = TerminalOutput(
        sink: error_output,
        supports_ansi: false,
      );
      diagnostics.writeln(diagnostics.safe('Scan operation failed. $error'));
      return RudraExitCode.software_error.value;
    }
  }

  /// Shows the optional local setup action once after an observed denial.
  void _show_access_hint() {
    if (access_denied_hint case final hint?) error_output.writeln(hint);
  }

  /// Pulls bounded latest snapshots using short requests until a terminal scan.
  Future<ScanSnapshot> _scan(ScanService scans, TargetPath root) async {
    final sink = output;
    TerminalGeometry? geometry() {
      if (sink is! Stdout || !sink.hasTerminal || !sink.supportsAnsiEscapes) {
        return null;
      }
      try {
        return TerminalGeometry(
          columns: sink.terminalColumns,
          rows: sink.terminalLines,
        );
      } on StateError {
        return null;
      } on StdoutException {
        return null;
      }
    }

    final renderer = BareTelemetryRenderer(
      output: sink,
      terminal_geometry: geometry() == null ? null : geometry,
    );
    const presenter = TelemetryPresenter(
      diagnostic_path_semantics: PosixTargetPathSemantics(),
    );
    var interrupted = false;
    var cancellation_sent = false;
    var phase = 0;
    final signals = sink is Stdout && sink.hasTerminal
        ? ProcessSignal.sigint.watch().listen((_) => interrupted = true)
        : null;

    try {
      var snapshot = await scans.start(root);
      while (true) {
        // The ranking is authoritative even when the last measurements
        // still describe active work. Never render that as a final sample.
        if (snapshot.status != ScanStatus.running &&
            snapshot.observations_pending) {
          return snapshot;
        }
        if (snapshot.progress.execution case final telemetry?) {
          renderer.render(
            presenter.present(
              telemetry,
              animation_phase: phase++,
              diagnostics: snapshot.diagnostics.execution,
              diagnostics_are_sampled: true,
            ),
          );
        }
        if (snapshot.status != ScanStatus.running) return snapshot;

        final id = snapshot.id!;
        if (interrupted && !cancellation_sent) {
          cancellation_sent = true;
          snapshot = await scans.cancel(id);
        } else {
          await Future<void>.delayed(const Duration(milliseconds: 125));
          snapshot = await scans.read(id);
        }
      }
    } finally {
      try {
        await signals?.cancel();
      } finally {
        renderer.close();
      }
    }
  }

  /// Translates a scan rejection or absent report into a CLI outcome.
  int _scan_exit(ScanStatus status) {
    final (message, code) = switch (status) {
      ScanStatus.invalid_path => (
        'The host rejected the scan path.',
        RudraExitCode.invalid_usage,
      ),
      ScanStatus.busy => (
        'The host already has an admitted scan.',
        RudraExitCode.host_conflict,
      ),
      ScanStatus.unavailable => (
        'The scan capability or execution is unavailable.',
        RudraExitCode.configuration_error,
      ),
      ScanStatus.cancelled => (
        'Scan cancelled before analysis finalized.',
        RudraExitCode.inspection_incomplete,
      ),
      _ => (
        'The host did not produce a scan report.',
        RudraExitCode.software_error,
      ),
    };
    error_output.writeln(message);
    return code.value;
  }
}
