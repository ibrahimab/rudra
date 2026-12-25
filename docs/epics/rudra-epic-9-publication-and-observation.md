# Rudra — Epic 9 — Foundational publication and observation

Implemented on `feat/telemetry` for architectural review. See
[ADR 0010](../decisions/0010-typed-publication-and-observation.md) for the
dependency graph, delivery contracts and lifetime rules.

**Publish facts once. Derive measurements once. Collect only what is needed.
Interpret independently.**

## What changed

| Capability | Implementation | Existing behavior preserved |
| --- | --- | --- |
| [Events](../../packages/events/README.md) | Stable exact-type channels, separate latest-value library | Coalescing state, slice identity and explicit invalidation |
| [Traversal](../../packages/traversal/README.md) | Entry, issue and settled-result publication | Scope, resource ownership, cancellation and coverage |
| [Telemetry](../../packages/telemetry/README.md) | Demand-driven projections, bounded mailboxes, passive reports and explicit VM archives | Mapper identities, typed queries, storage extension and bounded session transfer |
| [Diagnostics](../../packages/diagnostics/README.md) | Issue-only subscriptions, omitted counts, separately owned debug sinks | Grouping, immediate boundaries and sampled operational evidence |
| [Progress](../../packages/progress/README.md) | Independent source, accumulator, sampler and snapshot publisher | Monotonic timing, throughput, logical sizes, paths and validation |
| [Analysis](../../packages/analysis/README.md) | Ordered required collection and replay of sealed filesystem evidence | Analyzer identity, finalization and bounded largest-files heap |
| [Validation](../../packages/validation/README.md) | Shared structured validation below the SDK | Existing issue codes, validation order and exception types |
| [SDK](../../packages/sdk/README.md) and host | Compose subscriptions, publishers, projections and authorized codecs | Single scan ownership, authenticated state, workflow commits and pruning safeguards |
| [CLI](../../apps/cli/README.md) | Presents independent progress and diagnostics | Interactive ranking, plain output and development command boundaries |

A producer resolves publishers before a loop. The concrete event type is
selected where the fact originates. No central switch opens a filesystem
observation to discover where to send it. Required consumers still use the
existing success or failure observation. The analyzer orchestrator and
explicitly composed required consumers share the ordered collection contract.

Workflow processing publishes fresh committed outcomes after journal success.
Pruning publishes reviews and persisted revisions after the corresponding
decision, including reconciliation. A connected receipt describes what the
caller received. It supplies no new mutation authority or proof of a fresh
commit. Host installation, persistence, preflight, confirmation and native
revalidation remain on their established paths.

## Connected SDK examples

Import `package:rudra_sdk/rudra_sdk.dart`. The examples borrow a connected
`RudraSdk sdk` and an authorized `TargetPath base`. The application owns the
connection and calls `await sdk.close()` at shutdown.

### Observe facts without collecting records

```dart
final pages = sdk.events.subscribe<DirectoryInspectionPage>((page) {
  print((page.sequence, page.entries.length));
});
try {
  await sdk.filesystem.list(directory: base);
} finally {
  pages.cancel();
}
```

Delivery is synchronous in registration order. Subscribe to the exact declared
contract. Each handle is independent. A newly registered callback starts on
the next publication, including a nested publication. Cancellation skips
pending calls. Recursive delivery is depth first. Exceptions are diagnosed
and isolated. Keep callbacks bounded and synchronous. Use state observation
for replay and required processing for work whose failure must propagate.

### Capture once and query many times

```dart
final reporter = sdk.telemetry.reporter();
try {
  final accepted = await sdk.scans.start(base);
  if (accepted.id case final id?) {
    final snapshot = await sdk.scans.read(id);
    print((snapshot.status, snapshot.progress.execution?.total_observations));
  }
} finally {
  final report = reporter.report();
  final entries = report.records<TelemetryFilesystemEntry>();
  final issues = report.records<TelemetryInspectionIssue>();
  final samples = report.records<TelemetryExecutionSample>();
  print((report.is_complete, report.failures));
  print((entries.length, issues.length, samples.length));
}
```

Creation opens a local receipt window. The first synchronous `report()`
closes it and returns an immutable result. Repeated calls return the same
report. Independent windows can overlap. Cancelling a reporter records loss.
Cancelling a scan is a domain outcome. Neither closing nor cancelling a
reporter cancels, joins or extends the application operation.

The example can return a complete empty report while the scan is active.
Reading status does not flush a remote batch. To explicitly wait for pending
transfers, call `await sdk.scans.drain_captures()` while the reporter remains
open. This separate choice can wait for a running scan. It does not wait for
asynchronous stream handlers. Use `sdk.scans.read(id)` for current status,
measurements and diagnostic evidence.

### Select records for live observation

```dart
final samples = sdk.telemetry.observe<TelemetryExecutionSample>().listen(
  (sample) => print(sample.snapshot.total_observations),
  onError: (Object error) => print(error),
);
try {
  await sdk.scans.start(base);
  await sdk.scans.drain_captures();
} finally {
  await samples.cancel();
}
```

Local streams carry future mapped records without retaining a history. A
connected scan delivers its selected records in a **terminal batch**. This
stream is unsuitable for an interactive remote progress indicator. Handle
stream errors and cancellation explicitly. To process every input as a
condition of success, supply a required processor at the operation boundary.

### Reuse a dataset

```dart
final data = FilesystemDataset(report, execution_id: scan_id);
final top_ten = await data.analyze([LargestFilesAnalyzer(limit: 10)]);
final top_three = await data.analyze([LargestFilesAnalyzer(limit: 3)]);
print((top_ten.is_complete, top_three.is_complete));
```

Supply fresh analyzers for each pass. A lossy window is rejected. Verify
the selected types, execution and interval independently before drawing
conclusions about scope. Even an intact window can contain only part of the
execution. For the requested ranking use the host's finalized
`ScanReport.largest_files` and inspect `ScanReport.coverage` separately.
The host supplies every required observation in order and awaits processing
before advancing. Failure, cancellation or uncertain disposal cannot produce
a successful partial ranking.

### Save a sealed report

On the Dart VM also import `package:rudra_telemetry/rudra_telemetry_io.dart`.
For a report containing only standard scan records, pass a new `File file`
in an application-controlled private directory.

```dart
final schema = ScanCaptureSchema.standard;
final archive = TelemetryArchive(
  encode: schema.encode,
  decode: schema.decode,
  maximum_bytes: 1024 * 1024,
);
await archive.save(report, file);
final restored = await archive.read(file);
print((restored.id, restored.is_complete));
```

The example chooses a one MiB file limit. Other records need matching
codecs. Unsupported records, oversized files and I/O errors propagate.
The archive refuses overwrite. It is unencrypted and a failed write may
leave a partial file. The caller owns access, expiry and cleanup.

## Bounds and remote ownership

| Resource | Default or protocol limit | On exhaustion |
| --- | --- | --- |
| General reporter | 1,024 records | Preserve the prefix, mark capacity loss and detach |
| Live listener | 128 pending records | Detach, drain the prefix and signal overflow |
| Remote scan | 256 records, 256 KiB encoded record payload | Mark batch loss, preserve available evidence |
| Authenticated session | Four capture slots | Evict the oldest, surface failed retrieval |
| Operational diagnostics | 256 identities locally, 32 in a product scan | Count omitted occurrences separately |

Budgets apply per consumer. Custom mappers must bound record sizes and
execution time. An idle collector has no input subscriptions. At admission
the SDK requests the union of eligible wire types in demand. A private host
collector is ready before the first transition. With no matching demand the
client uses ordinary admission. A connected scan sends no per-entry messages.

Polling every 250 ms can narrow or release the original request. A later
window can receive a previously requested type on local delivery. It cannot
expand an existing request. Release can lag until the next poll. Session
replacement drops pending transfers with explicit loss and never retries
admission. Session and scan identities are checked together. No new
cross-session query, durable audit store or reconnectable history is implied.

## Migration from the unfinished branch

* Replace generic catch-all hooks and direct recording calls with typed
  publishers and `sdk.events.subscribe<T>()`. The SDK exposes a subscription
  interface. The registry owner controls its lifetime.
* Register `TelemetryMapper<Input, Record>` with a unique ID through
  `RudraSdk(configure_telemetry: ...)` or host instrumentation. Declare
  each output contract explicitly. A mapper may yield zero or many records.
  Additional scan records need matching versioned codecs on both peers.
* Remove execution-scoped reporter wrappers and zone-based association.
  Open a window directly. Query a sealed report or listen to selected
  records. Storage admission and sealing are synchronous. Persist separately.
* Use `ProgressSource`, `ExecutionProgress`, `ExecutionProgressSnapshot`,
  `ProgressAccumulator`, `ProgressSnapshotSampler` and `ProgressState`.
  Read `state.progress` or `snapshot.progress`. The old state wire key and
  validation codes remain stable. Deploy matched host and client builds.
  Strict older decoders may reject omitted-count evidence.
* Use `RudraInstrumentation(debug: ...)` to install optional debug sinks.
  Operational diagnostics work with debugging disabled. Progress publishes
  immediate initial and terminal snapshots and ordinary 250 ms samples.
  The CLI chooses presentation and shows no invented percentage.

## Evidence and limits

The [historical dispatch experiment](../observation-dispatch-experiment.md)
and [production benchmarks](../observation-production-benchmarks.md) cover
different implementations. Over 4,311,309 synthetic publications, production
AOT medians with four matches were 375.561 ms alone and 376.432 ms with 128
unrelated subscribers. At 32 matches production took 2.41 times direct
composition. There were zero unrelated callbacks. These measurements do
not estimate complete scan latency or per-record allocation.

Package tests cover mutation, reentry, disposal, demand, overflow, archives,
sampling, diagnostic bounds, required failure handling and replay. The
[SDK integration suite](../../packages/sdk/test/integration/observation_architecture_test.dart)
and [connected tests](../../apps/cli/test/features/scan/connected_observation_test.dart)
exercise independent composition, session isolation, closure during active
work, cancellation, replacement, truncation and the authoritative ranking.
See [development verification](../DEVELOPMENT.md#364-observation-development).

### Verification on 25 December 2026

| Check | Result on macOS arm64 |
| --- | --- |
| `./rudra check` | Dependencies resolved, 781 Dart files unchanged by formatting, analysis clean, all 17 package suites passed |
| Test totals | 2,277 passed, two unsupported-platform communication cases skipped on macOS, workspace root has no test directory |
| `./rudra build` | Production CLI compiled and passed the bundled command availability check |
| Documentation | 11 Dart examples analyzed with shared imports and example inputs, changed relative file links resolved |
| `git diff --check` | Clean |

Verification used matching builds and test fixtures. It excluded installation
into the user's login session, mixed-version deployment, unrestricted root
traversal and destructive benchmarks.

### Further decisions

Continuous remote streaming, larger or durable remote datasets, archive
protection and automatic retention policy would require separate decisions.
No additional analyzers, debug command, new pruning privileges or host
installation changes are included.
