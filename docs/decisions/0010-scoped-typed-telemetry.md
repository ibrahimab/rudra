# ADR 0010 — Typed telemetry, event hooks and scoped capture

**Status:** Proposed for architectural review  
**Date:** 25 December 2026  
**Related:** ADR 0004, ADR 0006, ADR 0007, ADR 0008, ADR 0009  
**Implementation:** Epic 9, local working tree

## Context

The host can process millions of filesystem observations during one scan.
The existing analyzer, execution sampler and diagnostic accumulator each
consume that observation for a different purpose. A directory listing already
transfers bounded pages. Workflow processing can restore many journal events
before appending a single new outcome. These facts have different lifetimes
and delivery requirements.

The SDK needs a way to observe existing models and capture related operations
before, during or entirely independently of a workflow. A connected scan
returns an admission identity while the host still owns traversal.

## Decision

### Ownership and dependency direction

`rudra_telemetry` owns typed mapper registration, hook dispatch, bounded
observation, scoped admission, retention contracts and immutable reports.
It uses Dart and the workspace's UUID dependency. The SDK depends on it.
Feature directories in the SDK own concrete projections. Host composition
owns one `RudraInstrumentation` for its trusted application lifetime. Each
frontend SDK owns its local telemetry runtime.

An event hook and a record subscription both need typed, ordered dispatch
with independently removable registrations. Both use `EventHooks`. Domain
values and derived records use separate instances. This gives hook producers
a publication-only capability and keeps types and lifecycles explicit.
There is no current dependency requiring a separate event package.

### Mapping and hooks

Each mapper has an explicit, nonblank, unique ID. Features use namespaced IDs.
Duplicate IDs fail at composition. A runtime snapshots the builder in
registration order. The concrete mapper retains its generic input and output
bindings even when stored through a widened reference. The input check is
Dart's `value is T`. Recording through an interface or `Object` therefore
selects all applicable mappers. An unknown input produces zero records.

Each mapper may emit zero or more immutable records. Dispatch preserves the
order of mappers and each iterable. Mapping or iteration failure keeps earlier
records, diagnoses the failing mapper, marks the active capture and permits
later mappers to run. Mapping is synchronous and demand-driven. A mapper
declaring an exact output type can be skipped for unrelated subscriptions.
Polymorphic output is filtered after mapping. Projection authors must copy
mutable inputs at mapping time. Standard projections copy scalar fields or
borrow deeply immutable domain values.

The hook registration handle identifies one attachment, including when a
function is attached twice. Synchronous callbacks execute in insertion order.
Removal skips pending delivery immediately. Additions take effect on the next
publication. An exception is isolated and diagnosed. Direct recursive
publication on the same dispatcher is suppressed and diagnosed. Asynchronous
callbacks are outside the hook contract. Declared asynchronous callbacks are
rejected and a callback returning a future during dispatch is detached.
A hook must finish bounded work on its isolate. The API lends it only the
published fact and ignores its result. Owners dispose the hook registry.

### Capture and storage

A reporter owns a UUID, a wall-clock interval, a monotonic stopwatch, a typed
subscription and one store. By default the operation owner captures all
mapped types within the retention budget. Later readers select types from
that same finalized report using `records<T>()`. Each `run` establishes a
zone extent. Only the
innermost extent of that runtime receives a record. Overlapping reporters
remain independent. Multiple runs on one reporter share its admission order.
A separately bound producer execution ID is optional. Workflow identity exists
only on workflow-specific projections.

`follow` admits a continuation before invoking it. Normal finalization closes
root admission, waits for admitted runs and their continuations, removes the
subscription and flushes storage once. A detached task loses access when its
extent ends. Awaiting a report from its own or a nested extent is rejected.
Repeated finalization returns the same future and immutable report. Operation
exceptions propagate and mark the report. Explicit cancellation revokes the
capture immediately, seals accepted records and identifies the partial result.
Domain owners retain control of the underlying operation. Runtime disposal
cancels open captures and awaits storage finalization.

`TelemetryCaptureStorage.try_append` is synchronous and must bound admission.
`finish` may flush asynchronously and must release adapter resources even on
failure. The factory receives capture ID, start time and capacity. Finalization
supplies end time, elapsed duration and observed failure categories. The
default memory store keeps at most 1,024 entries per reporter. Saturation
keeps the accepted prefix and marks capacity loss. A flush failure marks
storage failure. The reporter also checks the returned count. A future adapter
can save data through this port. Reports returned by this API have a bounded
in-memory view. Querying a larger archive would require a separate reader.

### Authoritative boundaries

| Producer boundary | Telemetry evidence |
| --- | --- |
| Validated directory batch in the SDK | Inspection identity, page sequence, immutable entries and issues, and terminal flag |
| Host traversal consumer | Successful filesystem entries and individual inspection issues |
| Scan admission and terminal decision | Host scan identity and lifecycle status |
| Traversal return after resource release | Requested base, status and coverage completeness |
| Epic 8C snapshot publication | Original validated immutable execution sample |
| Workflow processor after successful commit | Original newly appended typed outcomes for hooks, plus a committed result projected into one record per journal version |
| SDK workflow start or stop response | Submission resolution and its durable journal reference when available, including on an idempotent retry |
| SDK prune confirmation response | Existing immutable prune execution revision |

The directory service also records the original completed listing. The host
publishes the finalized scan report at successful completion. Features can
register additional projections against these result types. A producer
supplies its existing model once, independently of subscriber choices.

The workflow state machine and restoration path never publish these hooks.
Processing a pending command publishes only its fresh appends. Each committed
record carries the workflow ID, version, event type and submission correlation.
A frontend resolution describes an observed response. A standalone scan needs
no workflow identity or persistence lookup.

Execution-local accumulation, monotonic sampling, bounded latest-value state
publication, diagnostic snapshots and CLI presentation retain their Epic 8C/8D
owners. The tap runs at sample publication, before frontend coalescing can lose
intermediate samples. Analytical artifacts still come from the existing
`AnalyzerOrchestrator`. Scan coverage and report collection completeness are
independently observable.

### Connected capture

1. The SDK snapshots demand at scan admission. An ordinary scan uses the
   existing two-field request. Opted-in starts use a separate versioned
   request carrying the base, capture UUID and optional wire type selection. Live-only demand gets a fresh UUID.
2. The handler checks the trusted peer. The admitting message session owns its
   capture slots. A host reporter runs admission and follows the actual scan
   future through terminal outcome and final observations. The existing scan
   application issues the scan ID and enforces the single active scan rule.
3. The frontend returns admission promptly. A continuation pinned to the same
   session polls a small readiness response every 250 ms. Each lookup requires
   the session, capture ID and scan ID. Completed batches survive ordinary scan
   replacement within the session's four-slot limit. A claimed batch is removed.
4. The host can return up to 256 records, with a separate 256 KiB budget for
   encoded records. Encoding runs only for a terminal transfer. Additional
   mappings need matching versioned wire codecs for remote delivery. Missing
   representations, eviction, transport failure and overflow are explicit.
5. The SDK delivers the batch through its existing record dispatcher with the
   host scan ID bound to its entries. Local reports preserve receipt order and
   each batch preserves producer order. Consumers can group by execution ID.
   The protocol establishes no total clock order across processes.

A domain cancellation or execution failure propagates a typed capture reason,
even if the terminal record falls outside the retained prefix. Disconnect
retires the host session's captures and requests cooperative scan cancellation.
The SDK records an incomplete transfer if the batch becomes unreachable.
Connection replacement never retries admission or fetches from a new session.
SDK shutdown drains its transfers. Revoking the last local interest releases
the remote slot on the next poll. Zones are isolate-local. Other isolate or
process integrations must explicitly carry correlation and reconstruct an
owned scope at their own trusted boundary.

### Live delivery and resource bounds

Local live observation is future-only and typed. Each listener owns a FIFO
mailbox with a default limit of 128 records. A pause suspends draining.
Overflow detaches that listener, drains its accepted prefix when it can resume,
then reports a stream error and completion. Remote collection loss also signals
a live error. Other live listeners survive a single listener's overflow.
Captures synchronously admit their own records independently of live queues.

A scan's frontend raw observations arrive as one terminal batch. Attaching
after admission cannot retroactively request additional host types. Existing
scan state reads continue to provide progress during traversal. Selection
is fixed at admission and the host budget applies to the combined requested
types. Typed selections use the concrete wire types registered by both
peers. A scoped selection the frontend cannot name falls back to requesting
the full host set so missing representations remain visible. Count limits
bound retained references. Record authors also own the
size of each record. Transport framing supplies the outer byte limit.

## Alternatives considered

A process-global active reporter would mix concurrent executions. Collecting
all entries in the frontend would add transport and memory cost to every
scan. Capturing the latest-value state stream would omit raw observations
and could omit samples. Recording telemetry in the workflow journal would
change restoration and durability semantics. The implementation uses
execution-scoped admission and producer-side bounded retention.

## Consequences

The default path is memory-only and source-local. Large unrestricted scans
can deliberately yield partial reports. Narrow type selections support
captures of sparse events on large scans. A stalled synchronous extension
can consume isolate time. No user callback runs on the authoritative scan's
transport write path for individual entries. Benchmarks and behavioral tests
are deferred to the verification work in [Epic 9](../epics/rudra-epic-9-scoped-telemetry.md).
