import 'package:rudra_analysis/rudra_analysis.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_target_contracts/rudra_target_observation.dart';
import 'package:rudra_telemetry/rudra_telemetry.dart';

import 'directory_inspection_page.dart';

/// One validated page of a connected directory inspection.
final class TelemetryDirectoryPage implements TelemetryRecord {
  /// Snapshots [source] at recording time. The immutable entries and issues
  /// retain their order even if the producer reuses its page lists.
  TelemetryDirectoryPage.from_page(DirectoryInspectionPage source)
    : inspection_id = source.inspection_id,
      page = source.sequence,
      entries = List.unmodifiable(source.entries),
      issues = List.unmodifiable(source.issues),
      is_terminal = source.is_terminal;

  /// Identity shared by the pages of one listing.
  final String inspection_id;

  /// One-based sequence validated by the SDK.
  final int page;

  /// Successful observations, including their original paths and metadata.
  final List<FilesystemEntry> entries;

  /// Failures observed on this page.
  final List<InspectionIssue> issues;

  /// Number of successfully inspected entries on this page.
  int get entry_count => entries.length;

  /// Number of failed inspections on this page.
  int get issue_count => issues.length;

  /// Whether this page concluded the inspection.
  final bool is_terminal;
}

/// Adds independent success and failure projections to [registration].
void register_filesystem_telemetry(TelemetryRegistration registration) {
  registration
    ..add(
      TelemetryMapper<DirectoryInspectionPage, TelemetryDirectoryPage>(
        'rudra.filesystem.page',
        (page) => [TelemetryDirectoryPage.from_page(page)],
      ),
    )
    ..add(
      TelemetryMapper<FilesystemEntry, TelemetryFilesystemEntry>(
        'rudra.filesystem.entry',
        (entry) => [TelemetryFilesystemEntry(entry)],
      ),
    )
    ..add(
      TelemetryMapper<InspectionIssue, TelemetryInspectionIssue>(
        'rudra.filesystem.issue',
        (issue) => [TelemetryInspectionIssue(issue)],
      ),
    );
}
