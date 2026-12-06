import 'package:rudra_sdk/rudra_sdk.dart';

import '../../../core/rendering/bare/helpers/terminal_output.dart';
import '../../../core/rendering/helpers/terminal_text.dart';

/// Prints historical scan findings independently from later pruning outcomes.
///
/// Example:
/// ```dart
/// // report is the historical report of a completed scan.
/// final sink = StringBuffer();
/// ScanReportOutput(sink).report(report);
/// assert(sink.toString().contains('Analytical completeness'));
/// ```
final class ScanReportOutput {
  /// Borrows [sink] and uses plain, safe output for durable transcript lines.
  ScanReportOutput(StringSink sink)
    : _output = TerminalOutput(sink: sink, supports_ansi: false);

  /// Shared filesystem text and size output formatter.
  final TerminalOutput _output;

  /// Prints coverage, independent analysis completeness and full ranked paths.
  void report(ScanReport report) {
    final coverage = report.coverage;
    final ranking = report.largest_files;
    _output.heading('Scan report');
    _output.field(
      'Requested base',
      TerminalText.quote_path(report.requested_base.value),
    );
    if (report.established_base case final path?) {
      _output.field('Established base', TerminalText.quote_path(path.value));
    }
    _output.field(
      'Traversal coverage',
      coverage.is_complete ? 'COMPLETE' : 'INCOMPLETE',
    );
    _output.field('Observed entries', coverage.observed_entries);
    _output.field('Directories enumerated', coverage.enumerated_directories);
    _output.field('Expected exclusions', coverage.exclusion_count);
    _output.field('Inspection issues', coverage.issue_count);
    for (final issue in coverage.issue_counts.entries) {
      _output.field('  ${issue.key.name}', issue.value);
    }
    _output.field(
      'Analytical completeness',
      ranking.is_complete ? 'COMPLETE' : 'INCOMPLETE',
    );
    _output.field('Missing logical sizes', ranking.missing_logical_size_count);
    _output.heading('Largest files at scan time');
    if (ranking.files.isEmpty) _output.writeln('No eligible observed files.');
    for (final (index, file) in ranking.files.indexed) {
      _output.writeln(
        '${index + 1}. ${TerminalText.quote_path(file.path.value)}',
      );
      _output.writeln(
        '   Logical ${file.logical_size_bytes} B'
        '   Allocated ${_bytes(file.allocated_size_bytes)}',
      );
    }
  }

  /// Prints actual outcomes compared with their historical paths.
  void pruning(PruneExecution execution) {
    _output.heading('Pruning outcome');
    _output.field('Execution ID', execution.review.id);
    for (final (index, file) in execution.review.selection.files.indexed) {
      final result = execution.files[index];
      _output.writeln(
        '${result.status.name.toUpperCase()}  '
        '${TerminalText.quote_path(file.path.value)}',
      );
      if (result.issue case final issue?)
        _output.writeln('  ${prune_issue_label(issue)}');
      if (result.evidence case final evidence?) {
        if (result.status == PruneFileStatus.uncertain ||
            result.issue == PruneIssue.changed) {
          _output.writeln('  ${prune_check_label(evidence)}');
        }
      }
    }
  }

  /// Formats exact bytes without estimating reclaimed storage.
  String _bytes(int? size) => size == null ? 'unknown' : '$size B';
}

/// Presents an established pruning issue without claiming a path's live state.
String prune_issue_label(PruneIssue issue) => switch (issue) {
  PruneIssue.unverifiable => 'Required filesystem evidence was unavailable.',
  PruneIssue.changed => 'The file or its metadata changed since selection.',
  PruneIssue.symbolic_link => 'A symbolic link was found at this path.',
  PruneIssue.missing => 'The file was missing at revalidation.',
  PruneIssue.permission_denied => 'Permission denied.',
  PruneIssue.safeguard_unavailable =>
    'The host cannot guarantee removal of the exact reviewed file.',
  PruneIssue.removal_failed => 'The host reported a removal failure.',
  PruneIssue.interrupted => 'The removal effect could not be established.',
};

/// Describes evidence observed at a review or reconciliation boundary.
String prune_check_label(PruneCheck evidence) {
  final entry = evidence.current;
  if (entry == null) {
    final issue = evidence.issue;
    return issue == null
        ? 'Current observation unavailable.'
        : prune_issue_label(issue);
  }
  final metadata = entry.metadata;
  final identity = metadata.identity;
  return 'Observed ${entry.kind.name}, '
      'logical ${metadata.logical_size_bytes ?? 'unknown'} B, '
      'allocated ${metadata.allocated_size_bytes ?? 'unknown'} B, '
      'modified ${metadata.modified_at ?? 'unknown'}, '
      'identity ${identity?.filesystem_id ?? '?'}/${identity?.entry_id ?? '?'}.';
}
