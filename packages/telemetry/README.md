# rudra_telemetry

Register synchronous projections before constructing a collector. The
collector borrows an event registry and freezes the mapper order.

```dart
final registration = TelemetryRegistration()
  ..add(TelemetryMapper<int, Count>('example.count', (n) => [Count(n)]));
final collector = Telemetry(events: events, registration: registration);
final window = collector.reporter();
events.publisher<int>().publish(7);
final records = window.report().records<Count>();
print(records.single);
await collector.dispose();
```

Here `Count` is an immutable application-defined `TelemetryRecord`. Each
projection declares one output type and yields zero or more values. Only
active demand attaches input handlers. `observe<Count>()` provides selective
delivery with 128 pending records per listener by default. Overflow ends
that listener with an error after its accepted prefix.

A general reporter collects up to 1,024 records by default. Check
`is_complete` and `failures` before using a report. Closing is synchronous
and independent of domain completion. `TelemetryCaptureStorage` defines
synchronous retention. Import `rudra_telemetry_io.dart` separately to archive
sealed reports with explicit codecs and a file size bound.

Use `RequiredCollection<T>` for ordered, lossless inline processing. Await
each call and seal before finalization. See the [examples and transport
limits](../../docs/epics/rudra-epic-9-publication-and-observation.md).
