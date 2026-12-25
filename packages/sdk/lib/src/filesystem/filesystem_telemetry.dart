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

/// One successful, deeply immutable filesystem observation.
final class TelemetryFilesystemEntry implements TelemetryRecord {
  /// Retains the immutable [entry], including its original target path.
  const TelemetryFilesystemEntry(this.entry);

  /// Historical entry and observed metadata.
  final FilesystemEntry entry;
}

/// One failed inspection, in observation order before diagnostic aggregation.
final class TelemetryInspectionIssue implements TelemetryRecord {
  /// Retains an immutable [issue].
  const TelemetryInspectionIssue(this.issue);

  /// Original path, operation, category and message.
  final InspectionIssue issue;
}

/// Adds independent success and failure projections to [registration].
void register_filesystem_telemetry(TelemetryRegistration registration) {
  registration
    ..add(
      TelemetryMapper<DirectoryInspectionPage, TelemetryDirectoryPage>(
        'rudra.filesystem.page',
        (page) => [TelemetryDirectoryPage.from_page(page)],
        exact_output: true,
      ),
    )
    ..add(
      TelemetryMapper<FilesystemObservation, TelemetryFilesystemEntry>(
        'rudra.filesystem.entry',
        (model) sync* {
          if (model.entry case final entry?)
            yield TelemetryFilesystemEntry(entry);
        },
        exact_output: true,
      ),
    )
    ..add(
      TelemetryMapper<FilesystemObservation, TelemetryInspectionIssue>(
        'rudra.filesystem.issue',
        (model) sync* {
          if (model.issue case final issue?)
            yield TelemetryInspectionIssue(issue);
        },
        exact_output: true,
      ),
    );
}
