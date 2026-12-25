import 'package:rudra_analysis/rudra_analysis.dart';
import 'package:rudra_telemetry/rudra_telemetry.dart';
import 'package:test/test.dart';

import 'support/observations.dart';

void main() {
  test('independent rankings reuse the same immutable dataset and execution selection', () async {
    final time = DateTime.utc(2026);
    final report = TelemetryReport(
      id: 'window',
      started_at: time,
      ended_at: time,
      elapsed: Duration.zero,
      failures: const [],
      entries: [
        for (var index = 0; index < 1000; index++)
          TelemetryEntry(
            TelemetryFilesystemEntry(observed('/$index', index).entry!),
            execution_id: index.isEven ? 'a' : 'b',
          ),
        TelemetryEntry(
          TelemetryInspectionIssue(inspection_failure().issue!),
          execution_id: 'a',
        ),
      ],
    );
    final dataset = FilesystemDataset(report, execution_id: 'a');
    for (final limit in [1, 10]) {
      final result = await dataset.analyze([
        LargestFilesAnalyzer(limit: limit),
      ]);
      final ranking = result.artifacts_of<LargestFilesArtifact>().single;
      expect(ranking.files, hasLength(limit));
      expect(ranking.files.first.logical_size_bytes, 998);
      expect(ranking.files.last.logical_size_bytes, 1000 - 2 * limit);
    }
    final all = await FilesystemDataset(report)
        .analyze([LargestFilesAnalyzer(limit: 1)]);
    expect(
      all
          .artifacts_of<LargestFilesArtifact>()
          .single
          .files
          .single
          .logical_size_bytes,
      999,
    );
  });
}
