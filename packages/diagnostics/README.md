# rudra_diagnostics

Use one issue source per execution. Its typed subscription skips successful
entries. The owner supplies a target path and a private registry.

```dart
final source = InspectionDiagnosticsSource(base: base);
try {
  source.begin(execution_id: 1, observations: events);
  // Execute the inspection using the same events.
  await source.finish();
  print(source.total_issues);
} finally {
  await source.close();
}
```

The source groups by category, operation and path. It publishes
initial state and samples changes every 250 ms by default. Calling
`finish()` retires the issue subscription. Its future joins accepted issues
before final publication. Await it before reading final counts or closing
the source. Delivery loss invalidates the slice. The default
limit is 256 distinct identities. Product scans use 32. Omitted occurrences
are counted. Explicitly passing a null limit enables unbounded local grouping.

Attach `DebugObservation` separately at composition and dispose its sinks
when debugging ends. Treat paths as sensitive. Preserve target failures and
coverage independently. See [ADR 0010](../../docs/decisions/0010-typed-publication-and-observation.md).
