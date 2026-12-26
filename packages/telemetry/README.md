# rudra_telemetry

Register synchronous projections before constructing a collector. The
collector borrows an event registry and freezes the mapper order.

```dart
final registration = TelemetryRegistration()
  ..add(TelemetryMapper<int, Count>('example.count', (n) => [Count(n)]));
final collector = Telemetry(events: events, registration: registration);
final window = collector.reporter();
events.publisher<int>().publish(7);
final records = (await window.report()).records<Count>();
print(records.single);
await collector.dispose();
```

Here `Count` is an immutable application-defined `TelemetryRecord`. Each
projection declares one output type and yields zero or more values. Only
active demand attaches input handlers. Mapping runs later in one ordered
collector sequence. `observe<Count>()` provides selective stream delivery.
Use `await for` or `asyncMap` to await a live handler. A bare Dart `listen`
does not await its callback. Paused readers retain pending data until resume
or explicit stream cancellation. The old 128-record cutoff, constructor
option and overflow exception have been removed. Readers own their stream
errors and cancellation. Collector disposal leaves paused readers their
accepted prefix and done signal.

Creation and the first call to `report()` define a local admission interval.
The latter immediately stops further demand from this window and returns
one future for the sealed result. Earlier accepted inputs retain their
original recipients, even after narrowing, cancellation or late attachment.
A general reporter retains up to 1,024 records. Check `is_complete` and
`failures` before using a report. Cancellation marks a partial report.
`TelemetryFailure.delivery` covers failed admission or forced event loss.
`drain()` waits for the current projection prefix, excluding stream readers.
`TelemetryCaptureStorage` seals synchronously on the collector side. Import
`rudra_telemetry_io.dart` separately to archive sealed reports with explicit
codecs and a file size bound.

Use `RequiredCollection<T>` for ordered, lossless inline processing. Await
each call and seal before finalization. See the [examples and transport
limits](../../docs/epics/rudra-epic-9-publication-and-observation.md).
