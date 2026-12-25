# ADR 0010 — Typed publication and independent observation

**Status** Implemented for architectural review

**Date** 25 December 2026

**Related** ADRs 0004, 0006, 0007, 0008 and 0009

## Context

A traversal can produce millions of immutable facts. An earlier composition
sent every observation to execution measurement, issue aggregation, a generic
hook and an awaited analyzer. Most observations were irrelevant to diagnostics.
Adding an observer required modifying the operation. The proposed scoped
reporter also tracked running work and waited for it. A scan can continue on
the host long after its caller receives admission.

The [dispatch experiment](../observation-dispatch-experiment.md) separates
the legitimate cost of matching callbacks from unrelated visits and repeated
type lookups. Its timing results are synthetic. The current implementation
has additional subscription and failure semantics.

## Decision

Publish each fact at its production boundary. Derive measurements in one
capability. Share immutable references within an isolate. Resolve subscriptions
by declared generic type before high-frequency publication. Install optional
mapping, transport and retention only for actual demand. Keep interpretation
and persistence separate from collection.

### Ownership

Arrows point from each consumer to its workspace dependencies. External
libraries, testing dependencies and unrelated SDK services are omitted.

```text
rudra_events              -> Dart only
rudra_validation          -> Dart only
rudra_telemetry           -> events
rudra_progress            -> events, validation, target_contracts
rudra_diagnostics         -> events, validation, target_contracts
rudra_analysis            -> telemetry, target_contracts
rudra_traversal           -> events, scope, target_contracts
rudra_sdk                 -> events, validation, telemetry, progress, diagnostics,
                             analysis, traversal, scope, tree_shaking, target_contracts,
                             communication
rudra_host                -> SDK and native composition adapters
rudra_cli                 -> SDK and platform composition
```

The existing pure validator registry and its result types moved together into
`rudra_validation`. This lets both snapshot packages preserve the same
mandatory validation and exception identities without depending on the SDK.
The separate `rudra_state.dart` library in events owns latest-value delivery
and generic slice identities. The SDK still composes `RudraState`, coordinates
inputs, authorizes state observation and owns the wire codecs and selectors.
The stable progress slice ID remains `rudra.application.telemetry` for existing
state consumers. SDK applications now select `state.progress`.

The analysis package defines the two portable filesystem record contracts
needed to replay a dataset without an SDK dependency. SDK feature modules
provide the projections and wire representations. Telemetry knows neither
filesystem nor progress models.

### Four delivery contracts

| Contract | Delivery and failure | Lifetime |
| --- | --- | --- |
| Transient event | Synchronous, ordered, best effort, isolated errors | Current subscribers only |
| Latest state | Current value on attachment, one pending value per subscriber, explicit invalidation | Retained until replacement, retirement or closure |
| Required collection | Synchronous fast path or awaited completion in order, fail closed | One processing execution without buffering |
| Durable command and outcome | Existing owner checks, transactions, journals and replay | Persistence policy |

`EventRegistry.publisher<T>()` resolves a live channel once. The channel
contains no domain logic. The generic key is exact, regardless of the runtime
subclass of the value. Register for `WorkflowOutcomeEvent` to see committed
outcomes and `DirectoryInspectionPage` to see validated pages. A subscription
to `Object` sees only explicit publications on that key. No envelope, lookup,
model copy, serialization, scheduling or list copy is needed in channel delivery.

Each attachment owns an independent cancellation handle. Registration and
cancellation replace the listener list. Publication borrows the current list,
checks cancellation before each invocation and skips cancelled listeners.
Additions take effect on the next call, including a nested call. Recursive
publication runs depth first with a fresh view. Handlers must bound recursion
and synchronous work. Exceptions reach the owner's failure handler or the
developer log. Failure of that handler cannot change delivery to later
listeners. Declared asynchronous callbacks are rejected. A callback returning
a disguised future is detached and diagnosed. There is no implicit awaiting.

The owner disposes a registry to revoke pending and future delivery. Existing
publishers become inert. New acquisitions fail. Joined publishers resolve
both scopes up front and deliver in order. Disposing a private session scope
leaves the host and operation-local scopes intact. The SDK disposes sources
after their users release subscriptions. Paused latest-state subscribers can
delay source closure. The independent live telemetry mailbox cannot hold up
collector disposal.

### Boundaries and authority

* After traversal policy admits an entry, publish the existing
  `FilesystemEntry`. Publish each `InspectionIssue` at failure construction.
  Coverage belongs to traversal. Only a settled traversal publishes its result.
  The inspection application publishes entries and issues in native order.
  A connected directory service publishes validated pages, their entries and
  issues, and the completed listing at the local receipt boundary.
* The scan owner reserves its existing slot and drives local lifecycle
  transitions. Progress and diagnostics attach to that execution alone.
  Subscribers can see the running and terminal scan snapshots, inspection
  failures, sampled progress, settled traversal and finalized scan report.
  Domain failure or cancellation remains a scan outcome.
* Workflow processing publishes only fresh outcomes and the committed plan
  after the commit succeeds. Restoring history emits no new facts. A connected
  start or stop resolution describes a receipt, including an idempotent retry.
  It cannot establish that a new journal event was appended.
* Pruning publishes reviews and journaled execution revisions, including
  reconciliation, only after the corresponding decision succeeds. Connected
  clients observe their own review and confirmation responses. Nothing
  observed confers authorization. Preflight, revalidation, native safeguards
  and durable attempt ordering remain mandatory.

### Progress and diagnostics

`ProgressSource` owns elapsed time, latest path, counters, logical bytes and
throughput. It publishes the original validated snapshot before any slow
frontend can coalesce intermediate state. Startup and terminal publication
are immediate. Active sampling defaults to 250 ms. A generic
`ProgressSnapshotPublisher<T>` accepts feature-specific capture and delivery
functions. The SDK may disable progress without disabling coverage or ranking.
Without a reliable total, show activity and observed rates. Never infer a
completion percentage.

`InspectionDiagnosticsSource` subscribes only to issues. It groups by category,
operation and exact path and publishes initial, changed and terminal snapshots.
The default budget is 256 identities, with 32 on a product scan. The snapshot
distinguishes retained occurrences from omitted ones. Explicit null opts into
full local retention. `DebugObservation` owns separate, optional typed sinks.
Operational evidence and authoritative target errors survive disabled debugging.

### Telemetry and persistence

A frozen registration groups exact input types. At subscription changes the
collector selects relevant projections in registration order. A mapper declares
its output channel and can yield zero or many immutable records. A general
report attaches to all declared outputs, including registered remote types.
A live subscription selects declared outputs assignable to its type.
Mapping runs once per interested collector and input, independent of the number
of readers. A mapper failure preserves its prefix, marks affected windows,
signals affected listeners and leaves independent mappers eligible.

Live listeners retain a FIFO of at most 128 pending records by default.
Overflow detaches that listener. Its accepted prefix drains before the error
and completion. A default capture retains 1,024 entries. The first omitted
record marks capacity loss and revokes that window's demand. Admission or
sealing failure marks storage loss. Immutable reports support repeatable typed
queries. A custom store seals synchronously. An optional VM archive persists
a sealed report with explicit codecs and a byte budget. It never writes on
the publication path. Files contain sensitive evidence and require a private
location. They provide no authorization or audit guarantee.

A window begins at reporter creation and ends synchronously on the first
`report()` or `cancel()`. Calls are idempotent. Windows overlap, without
zones or operation enlistment. Integrity describes the eligible receipts
within that interval. Closing before a remote delivery can yield a complete,
empty report. Cancellation of a reporter marks its report partial. Scan
cancellation alone does not.

### Connected demand

The client intersects current demand with its scan wire schema at admission.
With no matching demand it uses the ordinary scan request. An opted-in start
pins a capture UUID and type IDs to the authenticated session. A private
registry and collector receive facts only from that admitted execution.
A different session cannot claim the batch, even under the same OS identity.

Host collection is ready before the first transition. The client polls for
readiness at 250 ms intervals. It can narrow or release the original demand.
New types require another admission. Each session retains at most four slots,
256 records per slot and 256 KiB of encoded record payload per terminal
transfer. Serialization occurs at the authorized transport boundary. No raw
per-entry IPC is required. A ready batch is consumed once. Disconnection
releases demand and invokes the existing cooperative scan retirement path.
There is no replay on a replacement session.

For a connected SDK, the receipt of each decoded record determines its window.
A later listener can see already requested types if delivery is still pending.
A terminal status read does not synchronize capture delivery. Observed
eviction, unsupported representation, overflow and transport loss are
reported explicitly. Batch-wide loss is conservative across its selected
types. There is no common host/client clock, global transaction or distributed
completion barrier.

### Required analysis and retrospective use

A requested analytical result establishes lossless demand before traversal.
`RequiredCollection<FilesystemObservation>` collects each existing immutable
value directly, with no telemetry record allocation, retention or optional
mailbox. Additional required processors and analyzers complete in order.
A failure terminates the collection, propagates, and prevents successful
finalization. Overlap and reentry are rejected. The orchestrator owns analyzer
identity and seals collection before finalizing once. Cancellation and
unconfirmed resource disposal suppress the ranking. The heap retains at most
the requested number of candidates.

`FilesystemDataset` rejects a lossy report. It lazily replays its selected
entry and issue records into fresh analyzers in receipt order. Dataset
integrity, operation coverage and analytical completeness answer different
questions. A partial interval or selective capture cannot establish the
largest files across a whole scan. Use the required host result for that claim.

## Alternatives and consequences

Runtime filtering visits unrelated subscribers. Per-event type lookup adds
work even for stable routes. A universal asynchronous bus would change
backpressure, completion and failure semantics. A latest-value stream would
discard required inputs. A capture scoped to execution would change ordinary
call lifetimes. Unconditional raw transfer would consume transport capacity
and expose paths beyond requested demand.

This decision trades subscription-time allocation and explicit composition
for constant routing work with respect to unrelated subscribers. Actual
matching callbacks, validation, mapping and analysis still cost time.
Synchronous extensions must be trusted and bounded. Larger archives,
reconnectable history and cross-process continuous raw streaming require
separate policy and resource decisions.
