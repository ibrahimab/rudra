import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:rudra_target_inspection/rudra_target_inspection.dart';

import '../../../core/cli/rudra_exit_code.dart';
import '../../../core/rendering/terminal_output.dart';

/// Demonstrates observation-driven largest-files analysis.
///
/// Composes authoritative scope, tree-shaking, traversal and
/// analytical capabilities without requiring host connectivity.
///
/// The command is a development experiment, not the production
/// scanning application feature.
///
/// No observations or analytical artifacts are persisted.
///
/// Example:
/// ```bash
/// ./rudra playground largest-files /absolute/path
/// ./rudra playground largest-files --limit 20 /absolute/path
/// ```
final class LargestFilesCommand extends Command<int> {
  /// Canonical name within the playground command group.
  static const command_name = 'largest-files';

  /// Creates the experiment using [sink] for formatted output.
  ///
  /// Configures the optional positive candidate limit.
  ///
  /// Construction performs no filesystem operations.
  LargestFilesCommand(StringSink sink) : _sink = sink {
    argParser.addOption(
      'limit',
      defaultsTo: LargestFilesAnalyzer.default_limit.toString(),
      help: 'Maximum number of ranked regular files.',
    );
  }

  /// Borrowed output destination.
  final StringSink _sink;

  /// Command invocation identifier.
  @override
  String get name => command_name;

  /// Description displayed in development CLI help.
  @override
  String get description =>
      'Rank the largest observed files within an absolute scope.';

  /// Expected command invocation syntax.
  @override
  String get invocation =>
      'rudra playground largest-files [--limit N] /absolute/path';

  /// Executes the largest-files analysis experiment.
  ///
  /// Validates the requested filesystem path and candidate limit
  /// before beginning traversal.
  ///
  /// Finalizes analytical artifacts only after traversal has
  /// completed and its resources have been released.
  ///
  /// Returns [RudraExitCode.success] for complete results.
  ///
  /// Returns [RudraExitCode.inspection_incomplete] for incomplete
  /// coverage, incomplete analysis or cancelled traversal.
  ///
  /// Returns [RudraExitCode.configuration_error] when the native
  /// playground is unavailable on the current operating system.
  ///
  /// Usage errors and fatal execution failures propagate.
  @override
  Future<int> run() async {
    final arguments = argResults!;

    if (arguments.rest.length != 1) {
      usageException('Supply exactly one absolute directory or file path.');
    }

    final limit = int.tryParse(arguments.option('limit')!);

    if (limit == null || limit <= 0) {
      usageException('The candidate limit must be a positive integer.');
    }

    final TargetPath base;

    try {
      base = TargetPath(arguments.rest.single);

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

    output.heading('Largest-files experiment');

    output.field('Requested base', base.value);
    output.field('Candidate limit', limit);

    // Compose an entire-base scope using the existing capabilities.
    final scope = filesystem.scope.entire(base: base);

    final effective_scope = filesystem.tree_shaking.shake(scope);

    final orchestrator = AnalyzerOrchestrator([
      LargestFilesAnalyzer(limit: limit),
    ]);

    final stopwatch = Stopwatch()..start();

    // Traversal delivers observations directly to the composed
    // analyzers without retaining a filesystem inventory.
    final traversal = await filesystem.traversal.traverse(
      scope: effective_scope,
      on_observation: orchestrator.analyze,
    );

    _print_coverage(output, traversal);

    // A cancelled or fatally failed examination must never
    // be represented as successfully finalized analysis.
    if (traversal.status != TraversalStatus.completed) {
      stopwatch.stop();

      output.writeln('Traversal cancelled; no analysis report finalized.');

      return RudraExitCode.inspection_incomplete.value;
    }

    final report = orchestrator.finalize();

    stopwatch.stop();

    _print_report(output, report, stopwatch.elapsed);

    return traversal.coverage.is_complete && report.is_complete
        ? RudraExitCode.success.value
        : RudraExitCode.inspection_incomplete.value;
  }

  /// Renders the terminal [traversal] result using [output].
  ///
  /// Coverage remains distinct from analytical completeness.
  /// Expected exclusions are not represented as inspection failures.
  void _print_coverage(TerminalOutput output, TraversalResult traversal) {
    final coverage = traversal.coverage;

    output.heading('Traversal result');

    output.field('Status', traversal.status.name, TerminalOutput.cyan);

    output.field('Established base', traversal.established_base?.value);

    output.field(
      'Coverage',
      coverage.is_complete ? 'COMPLETE' : 'INCOMPLETE',
      coverage.is_complete ? TerminalOutput.green : TerminalOutput.yellow,
    );

    output.field('Observed entries', coverage.observed_entries);

    output.field('Directories enumerated', coverage.enumerated_directories);

    output.field('Expected exclusions', coverage.exclusion_count);

    output.field(
      'Inspection issues',
      coverage.issue_count,
      coverage.issue_count == 0 ? TerminalOutput.green : TerminalOutput.yellow,
    );

    if (coverage.issue_counts.isNotEmpty) {
      output.heading('Inspection issue breakdown');

      for (final issue in coverage.issue_counts.entries) {
        output.field(issue.key.name, issue.value, TerminalOutput.yellow);
      }
    }
  }

  /// Renders the finalized [report] and total [elapsed] duration.
  ///
  /// [output] supplies safe terminal presentation.
  ///
  /// Displays the artifact's logical ranking independently of
  /// filesystem-reported allocated size.
  void _print_report(
    TerminalOutput output,
    AnalysisReport report,
    Duration elapsed,
  ) {
    final artifact = report.artifacts_of<LargestFilesArtifact>().single;

    output.heading('Analysis report');

    output.field(
      'Analytical completeness',
      report.is_complete ? 'COMPLETE' : 'INCOMPLETE',
      report.is_complete ? TerminalOutput.green : TerminalOutput.yellow,
    );

    output.field('Missing logical sizes', artifact.missing_logical_size_count);

    output.field('Candidate limit', artifact.limit);

    output.field('Ranked files', artifact.files.length);

    output.field(
      'Execution time',
      '${elapsed.inMilliseconds} ms',
      TerminalOutput.cyan,
    );

    output.heading('Largest files (logical size)');

    for (final (index, file) in artifact.files.indexed) {
      _print_file(output, index + 1, file);
    }

    if (artifact.files.isEmpty) {
      output.writeln('  No eligible regular files.');
    }

    output.writeln();

    output.writeln(
      output.color(
        'Observed sizes do not represent reclaimable disk space.',
        TerminalOutput.dim,
      ),
    );

    output.writeln();
  }

  /// Renders one ranked [file] at the supplied [rank].
  ///
  /// [output] escapes untrusted filesystem paths and formats
  /// observed sizes for presentation.
  ///
  /// Missing metadata remains explicitly unavailable.
  void _print_file(TerminalOutput output, int rank, RankedFile file) {
    final rank_label = output.color('$rank.', TerminalOutput.cyan);

    final size_label = output.color(
      output.format_size(file.logical_size_bytes),
      TerminalOutput.green + TerminalOutput.bold,
    );

    final path_label = output.safe(file.path.value);

    output.writeln('  $rank_label $size_label  $path_label');

    output.field('    Logical size', '${file.logical_size_bytes} B');

    output.field(
      '    Allocated size',
      output.format_size(file.allocated_size_bytes),
    );

    final identity = file.identity;

    if (identity != null) {
      output.field('    Filesystem identity', identity.filesystem_id);

      output.field('    Entry identity', identity.entry_id);
    }

    output.writeln();
  }
}
