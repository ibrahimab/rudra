# rudra_progress

Own execution measurement independently of collection and presentation.
Supply an execution-local event registry and close the source after use.

```dart
final source = ProgressSource();
try {
  final active = source.begin(observations: events);
  // Publish entries and issues on events during this execution.
  await active.finish(ExecutionProgressStatus.completed);
  print(source.current.execution!.total_observations);
  source.retire();
} finally {
  await source.close();
}
```

Entry and issue callbacks share a FIFO. Each periodic tick records a
monotonic time and places a marker behind the matching input prefix.
`finish` cuts admission and freezes elapsed time immediately. Its future
settles after the terminal snapshot, before retirement or source closure.
Only owners needing final measurements join it. Ordinary samples default
to 250 ms. `observe()` coalesces pending state. Supply an optional snapshot
publisher to share the original immutable measurements with other observers.
Counters, elapsed time, logical sizes, throughput and latest path do not
establish a total. A frontend needs a reliable total to show a percentage.
Cancel paused state subscriptions before closing the source.

See [SDK usage](../../docs/epics/rudra-epic-9-publication-and-observation.md).
