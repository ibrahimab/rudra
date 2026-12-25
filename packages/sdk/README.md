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
for the admitting session. Check report integrity before replay.

See [Epic 9](../../docs/epics/rudra-epic-9-publication-and-observation.md)
for SDK examples, extension points and migration.
