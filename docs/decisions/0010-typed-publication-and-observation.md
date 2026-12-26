# ADR 0010 — Typed publication and independent observation

**Status** Implemented for architectural review

**Date** 25 December 2026, revised 27 December 2026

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
| Transient event | Non-awaiting admission, FIFO completion, isolated failures | Current subscribers and their accepted prefixes |
| Latest state | Current value on attachment, one pending value per subscriber, explicit invalidation | Retained until replacement, retirement or closure |
| Required collection | Synchronous fast path or awaited completion in order, fail closed | One processing execution without buffering |
| Durable command and outcome | Existing owner checks, transactions, journals and replay | Persistence policy |

`EventRegistry.publisher<T>()` resolves a live channel once. The channel
contains no domain logic. The generic key is exact, regardless of the runtime
subclass of the value. Register for `WorkflowOutcomeEvent` to see committed
outcomes and `DirectoryInspectionPage` to see validated pages. A subscription
to `Object` sees only explicit publications on that key. No envelope, lookup,
model copy or serialization is required per local event. With no demand
the call returns immediately.

### Admission, delivery and processing

Structural decoupling keeps producers independent of consumer types.
Temporal decoupling separates acceptance of a fact from the work and
completion of its consumers. The synchronous implementation at `042e0a1`
supplied only the first property. Its [measurements](../observation-production-benchmarks.md)
remain the control for this revision.

The channel appends a reference to a growing segment. A fresh segment
reserves one cursor per matching registration using the immutable snapshot
of typed callback and handle records. The segment closes on a membership
change, a full segment, a reader starting, an explicit prefix cut or another
delivery following it on a shared sequence. This last rule also handles
duplicates and interleaving across types. All readers see the same immutable
prefix. After sealing, no publisher retains the list. A slow reader retains
its remaining segments without duplicating models for every subscriber.
Alternating types on a shared sequence can create very short runs.

| Boundary | Ordering and ownership |
| --- | --- |
| Single handle | A callback starts only after the previous invocation or returned future settles. A failed invocation is diagnosed once and never retried. |
| Independent handles | No relative start or completion order. Duplicates are independent. |
| Shared `EventSequence` | One FIFO across types and registries in publication order. Same-channel duplicates enter in registration order. A scheduled action is a marker in this FIFO. |
| Joined publishers | Pre-resolved first scope then second for admission. Each has its own lifetime. Share a sequence to order callbacks across both. |
| Recursive publication | Appends after the accepted prefix. No depth-first delivery. Attachments see only later publications. Cancellation cannot change earlier eligibility. |
| Scan lifecycle | Sources attach before the first traversal input. The report and terminal status can precede derived samples. Each source finalizes behind its own accepted inputs. |

A timer starts an idle sequence. A turn checks time every 16 ordinary
callbacks and yields after roughly 2 ms or 1,024 deliveries. A contiguous
batch can cross a check boundary. These are scheduling targets only.
`subscribe_batches` supplies unmodifiable variable-length lists. Consumers
can submit sendable batches to workers without delaying publication or
forcing transport on other listeners. A batch error applies to the whole
invocation. The adapter owns any partial effects and recovery.

Async delivery removes call-stack waits and dependencies on returned
futures. Dart cannot preempt arbitrary synchronous work on a shared isolate.
CPU work, synchronous extensions, microtask storms, garbage collection and
memory pressure can delay producer turns. Moving CPU work to another
isolate trades identity and sendability constraints, startup, copying and
contention for parallel execution. A universal worker per subscriber would
reject some callbacks and models and impose those costs on light consumers.
No generic scheduler can guarantee constant wall time under arbitrary load.

### Completion and loss

* Publication returns after local admission attempts. A handle, sequence
  or registry `drain()` captures a prefix while later admission continues.
  A registry joins owned registrations, including retiring ones. Sequence
  actions and derived publications are separate work. There is no implicit
  transitive barrier. Bound any feedback loop that publishes new facts.
* Handle `cancel()` and registry `retire()` or `dispose()` close admission
  synchronously. Publishers become inert on registry retirement and new
  acquisition fails. `done` settles after the relevant registrations finish.
  Cancel from inside a handler without awaiting the handler's own barrier.
  Explicit joins belong outside the sequence. A never-settling future can
  keep its own completion pending indefinitely.
* Handle `discard()` and registry `abort()` remove pending deliveries only.
  Running callbacks retain ownership. Return counts, cumulative `lost`,
  per-handle `on_loss` and registry diagnostics expose loss. An earlier
  barrier settles after processing or explicit discard. Inspect integrity
  separately from settlement. A subscription can still be aborted during
  graceful retirement. Sequence actions remain the scheduling owner's work.
* A catchable admission failure such as a rejected timer reservation
  reports an `EventLoss` with its cause for affected registrations.
  Independent reservations continue. Ordinary callback errors reach the
  registry sink or developer log, including asynchronous errors. Diagnostic
  failures are isolated. A lagging consumer is never automatically dropped,
  throttled or treated as a failed operation.
* Pending delivery uses finite process memory, with no arbitrary backlog
  cap. Allocation failure can also defeat error reporting. Fatal VM or
  process loss cannot guarantee recovery or a last notification. An
  interrupted run has no certified final report. Crash-proof evidence
  requires the established durable application path. No spill store,
  implicit persistence or infinite-memory guarantee is introduced.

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
frontend can coalesce intermediate state. Startup establishes the initial
sample. A timer records a monotonic reading at each sampling boundary and
inserts a marker behind all previous entries and issues. The finish call
cuts off new inputs and records the terminal reading before the drain.
Terminal publication uses the resulting counters and frozen clock. Callback
processing speed never supplies the denominator. Active sampling defaults
to 250 ms. A generic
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

Input registration changes freeze the audience of each demanded projection.
All generations share a collector sequence. Remote receipts and loss markers
enter that same sequence. Overlapping reporters share immutable entries.
A Dart single-subscription stream owns paused live delivery. The earlier
128-record cutoff and redundant mailbox are removed. Live cancellation
explicitly abandons unread stream data. A paused reader can retain memory
after collector disposal until it resumes or cancels. Use sequential stream
consumption for async handlers. A bare stream listen callback returns void.

A default capture retains 1,024 entries. The first omitted
record marks capacity loss and revokes that window's demand. Admission or
sealing failure marks storage loss. Forced input loss marks delivery
failure. These history limits are independent of pending processing,
coalesced presentation and durable evidence. Immutable reports support repeatable typed
queries. A custom store seals synchronously. An optional VM archive persists
a sealed report with explicit codecs and a byte budget. It never writes on
the publication path. Files contain sensitive evidence and require a private
location. They provide no authorization or audit guarantee.

A window begins at reporter creation. The first `report()` or `cancel()`
cuts admission immediately and records the end time. The returned future
waits for that mapping prefix and seals the store once. Repeated calls
return the same future. Later receipts cannot enter an earlier window.
Windows overlap, without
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

Host collection is ready before the first transition. The authenticated
slot binds to the admitted execution's measurement future. It waits for
derived samples, retires only that slot's registry, then awaits its report
before making the batch available. A failed measurement join is observable
as delivery loss. An unexpected failure of finalization makes retrieval
unavailable. The client polls for
readiness at 250 ms intervals. It can narrow or release the original demand.
New types require another admission. Each session retains at most four slots,
256 records per slot and 256 KiB of encoded record payload per terminal
transfer. Serialization occurs at the authorized transport boundary. No raw
per-entry IPC is required. A ready batch is consumed once. Disconnection
releases demand and invokes the existing cooperative scan retirement path.
There is no replay on a replacement session.

For a connected SDK, the receipt of each decoded record determines its window.
A later listener can see already requested types if delivery is still pending.
A terminal status read does not synchronize capture delivery. A bounded
batch and its integrity evidence enter the client in the same turn.
`drain_captures()` joins admitted transfers. A later `await reporter.report()`
joins local projection and retention. Observed
eviction, unsupported representation, overflow and transport loss are
reported explicitly. Batch-wide loss is conservative across its selected
types. There is no common host/client clock, global transaction or distributed
completion barrier.

### Required analysis and retrospective use

A requested analytical result establishes lossless demand before traversal.
`RequiredCollection<FilesystemObservation>` collects each existing immutable
value directly, with no telemetry record allocation, retention or optional
mailbox. Additional required processors and analyzers complete in order.
A deferred required queue could instead join at finalization, but would
retain an inventory while a processor lagged and change fail-fast traversal
and cancellation behavior. Keep the existing synchronous fast path and
await asynchronous required work before advancing. A failure terminates
the collection, propagates, and prevents successful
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
work even for stable routes. A single shared queue would serialize independent
consumers. A microtask
per delivery multiplies scheduling cost and can starve timer and IPC events.
A latest-value stream would
discard required inputs. A capture scoped to execution would change ordinary
call lifetimes. Unconditional raw transfer would consume transport capacity
and expose paths beyond requested demand.

This decision trades subscription-time allocation and explicit composition
for constant routing work with respect to unrelated subscribers. Actual
matching callbacks, validation, mapping and analysis still cost time.
Keep shared-isolate synchronous work short or use a consumer-owned worker.
Larger archives,
reconnectable history and cross-process continuous raw streaming require
separate policy and resource decisions.
