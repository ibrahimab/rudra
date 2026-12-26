# rudra_analysis

Supply `AnalyzerOrchestrator.collect` as the required traversal callback.
Await each input. Finalize once after successful traversal and confirmed
resource release. Optional streams and reports cannot guarantee this delivery.
`LargestFilesAnalyzer(limit: 10)` retains up to ten ranking candidates.

For a separate retrospective analysis, select the producer from an intact
sealed report and provide fresh analyzers on each pass. Obtain the report
with `await reporter.report()`. This joins its admission window. A complete
window may still cover only part of a scan.

```dart
final dataset = FilesystemDataset(report, execution_id: scan_id);
final result = await dataset.analyze([LargestFilesAnalyzer(limit: 10)]);
print(result.artifacts_of<LargestFilesArtifact>().single.is_complete);
```

Collection integrity, traversal coverage and sufficiency of metadata must
each be assessed independently. The [Epic 9 examples](../../docs/epics/rudra-epic-9-publication-and-observation.md)
describe connected delivery and bounded capture.
