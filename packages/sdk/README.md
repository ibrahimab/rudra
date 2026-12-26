# rudra_sdk

Import `package:rudra_sdk/rudra_sdk.dart` and connect to an authorized host.
The SDK re-exports domain models, state and observation APIs.

```dart
final sdk = RudraSdk();
try {
  await sdk.connect();
  final page_count = <int>[];
  final handle = sdk.events.subscribe<DirectoryInspectionPage>(
    (page) => page_count.add(page.entries.length),
  );
  try {
    await sdk.filesystem.list(directory: TargetPath('/workspace'));
    await handle.drain();
    print(page_count.length);
  } finally {
    handle.cancel();
  }
} finally {
  await sdk.close();
}
```

Use a readable target-native directory. `sdk.events` observes local facts.
`sdk.telemetry.reporter()` opens a passive record window. For active scan
progress use `sdk.scans.read(id)` and inspect `progress` and `diagnostics`.
Connected scan telemetry arrives in a bounded terminal transfer authorized
for the admitting session. To include it, keep the window open through
`await sdk.scans.drain_captures()`, then await `reporter.report()`. Check
integrity before replay. A terminal scan may have `observations_pending`.
Its status and requested ranking are already authoritative. The host can
join derived snapshots with `ScanApplication.observations_done(id, owner)`.
SDK closure stops local event admission. Await a registration's `done`
separately if its accepted work matters to the caller.

See [Epic 9](../../docs/epics/rudra-epic-9-publication-and-observation.md)
for SDK examples, extension points and migration.
