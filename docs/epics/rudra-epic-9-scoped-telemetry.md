# Rudra — Epic 9: Typed telemetry, capture and event hooks

**Status:** Implemented in the working tree for architectural review  
**Baseline:** `4ae650c`  
**Architectural decision:** [ADR 0010](../decisions/0010-scoped-typed-telemetry.md)

## Delivery

The pure-Dart telemetry package owns recording, observation, capture and
storage contracts. The SDK composes filesystem, traversal, scan, execution
sample, workflow and pruning projections. Host composition shares the
instrumentation across its scan and workflow applications. Traversal,
analysis, SQLite, platform adapters and CLI rendering retain their existing
contracts. The largest-files playground and local storage-report artifacts
were present during inspection.

## Recording and observing a page

A directory inspection delivers validated pages. The SDK records each
existing page with `_recorder?.record(batch)`, then records the assembled
`DirectoryListing` when it returns it. The standard page mapper snapshots
the page number, entries, issues and terminal flag. A listener can inspect
the actual paths and metadata as the pages arrive.

```dart
// sdk is connected to the host that owns /workspace.
final subscription = sdk.telemetry.observe<TelemetryDirectoryPage>().listen(
  (page) {
    for (final entry in page.entries) {
      print((page.page, entry.path.value));
    }
  },
  onError: (Object error) => print(error),
);
try {
  await sdk.filesystem.list(directory: TargetPath('/workspace'));
} finally {
  await subscription.cancel();
}
```

This listener needs no reporter. Directory inspections are paginated.
Recursive scans produce traversal observations and execution samples.

## Capturing once and querying afterward

The operation owner opens a reporter around the work it wants to capture.
The default scope admits every mapped record produced by that work, subject
to its retention limits. Analysis can be designed after collection.

```dart
final reporter = sdk.telemetry.reporter();
await reporter.run(() => sdk.scans.start(TargetPath('/workspace')));
final report = await reporter.report(); // Waits for the admitted scan.
```

Two consumers can read different facts from the same immutable report.
Both queries operate on the retained records in memory.

```dart
final entries = report.records<TelemetryFilesystemEntry>();
final issues = report.records<TelemetryInspectionIssue>();
print((report.id, entries.length, issues.length, report.failures));
```

`report.is_complete` describes capture integrity. For example, an empty
issue collection in a truncated report cannot establish that the scan saw
zero issues. An analysis requiring exhaustive evidence can inspect both the
capture's failures and the scan's traversal coverage.

One reporter can group multiple calls to `run` before finalization.
`records<T>(execution_id: id)` distinguishes scans in that case. An owner
with an explicit retention budget can optionally select types at capture
time. That choice limits what future readers can query.

## Adding a mapping and hook

A feature can register two additional mappers for the same public
`DirectoryInspectionPage` input. One recorded page then yields its standard
page record, a separate record for every entry, and a separate record for
every issue. The directory service still records the page once. Removing
either mapper or cancelling a listener requires no producer change.

```dart
final sdk = RudraSdk(configure_telemetry: (registration) {
  registration
    ..add(TelemetryMapper<DirectoryInspectionPage, TelemetryFilesystemEntry>(
      'example.page.entries',
      (page) => page.entries.map(TelemetryFilesystemEntry.new),
      exact_output: true,
    ))
    ..add(TelemetryMapper<DirectoryInspectionPage, TelemetryInspectionIssue>(
      'example.page.issues',
      (page) => page.issues.map(TelemetryInspectionIssue.new),
      exact_output: true,
    ));
});
```

A host can attach to a specific original event. Its composition factory
returns the instrumentation to the host, which owns disposal. Each hook has
an independent cancellation handle.

```dart
final instrumentation = RudraInstrumentation();
final hook = instrumentation.events.on<WorkflowEndedEvent>(
  (event) => print(event.workflow_id),
);
// Supply this instrumentation via HostComposition.create_instrumentation.
// After the consumer's interest ends:
hook.cancel();
```

The same reporter API accepts `storage: storage_factory`. A future adapter
can open one store per capture, synchronously admit to a bounded write queue,
and flush when the reporter seals. The store receives events already mapped
to immutable records. The default composition opens only memory stores.

## Verification scope

Formatting, workspace dependency resolution and static analysis apply to this
delivery. Test implementation and execution are deferred. The next verification
pass should cover the following cases.

| Area | Deferred verification |
| --- | --- |
| Registration and ownership | Widened mapper/model references, interface and subtype matches, duplicate IDs, frozen snapshots, zero/many outputs, iterator failure after a yield, mutation of the original input |
| Hook dispatch | Multiple attachments, removal during delivery, additions, diagnostic errors, recursion, asynchronous callback rejection, disposal |
| Scope isolation | Interleaved and nested captures, multiple runs, delayed timers after scope exit, admitted continuations during finalization, ancestor self-wait, repeated sealing and cancellation |
| Storage | Empty and exact-limit captures, first overflow, unrelated remote loss followed by valid local records, throwing append, delayed flush, short flush, failed flush and runtime disposal |
| Live delivery | Pause/resume around overflow, listener cancellation during a callback, independent fast and slow listeners, release of paused subscriptions |
| Connected scans | Admission preceding traversal completion, cancellation, invalid root, analyzer or native failure, session replacement, disconnect during receipt, rapid replacement, four-slot eviction and foreign-session lookup |
| Transport | Ordinary request compatibility, mixed supported and unsupported codecs, malformed request and batch, filtered wire demand, one-record and batch byte limits |
| Feature integrity | Original sampled/terminal values versus coalesced CLI state, independent diagnostics, workflow rollback/replay/retries, receipt IDs and workflow version order, directory page sequencing and prune revision immutability |
| Scale | Multi-million-observation traversal with no demand, sample-only demand, full capture overflow and paused listeners. Measure peak memory, allocation rate, frames and host responsiveness |

Larger disk-backed reads, persistent history, new analytics and report
presentation remain separate design work.
