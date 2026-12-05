# Rudra — Epic 7: Centralized Host and Frontend Synchronization

**Status:** Complete — implementation, automated regression
verification and native macOS acceptance verified.
**Created:** 24 November 2026
**Updated:** 3 December 2026
**Repository:** https://github.com/ibrahimab/rudra
**Planning baseline:** `86cb08462467260afee8beba5f90d05be3aab33b`
**Predecessors:** [Epic 6 — Architectural Realignment](rudra-epic-6-architectural-realignment.md) and [Epic 6C — Observability and Future Trusted Host Direction](rudra-epic-6c-observability-and-trusted-host-direction.md)
**Architectural authority:** [ADR 0006 — Event-Sourced Workflow and Reactive SDK Architecture](../decisions/0006-event-sourced-workflow-architecture.md) and [ADR 0007 — Hierarchical Ownership and Encapsulated Composition](../decisions/0007-hierarchical-ownership-and-encapsulated-composition.md) and [ADR 0008 — Machine-Wide Persistence and Transport-Independent Connectivity](../decisions/0008-machine-wide-persistence-and-transport-independent-connectivity.md)

## 1. Purpose

Move Rudra's trusted application execution and persistence ownership out of independent frontend processes into **one per-user, long-running Rudra Host**. The host executes the existing SDK application machinery and distributes validated committed application state to connected frontends.

**The host must be platform-agnostic by design**, like the existing filesystem, workflow and state features. Portable host contracts, extension registries and orchestration belong in `packages/sdk/lib/src/host/`. Native host capabilities live under their owning features in `packages/host/lib/src/`.

The independent `packages/communication/` package owns native communication mechanisms, transport contracts, peer authentication, session management and generic messaging infrastructure. RudraHost constructs and maintains its communication instance by default, while allowing explicit substitution through contracts.

`packages/host` provides reusable headless composition, establishing trusted identity, exclusive ownership and persistence resources before executing the SDK host. The modular CLI provides the launch command.

The immediate deliverable is a **small, working local macOS host using those portable boundaries**, not a generalized distributed-services framework or an implementation of all three desktop operating systems at once. Windows and Linux must be implementable by adding platform adapters and registering them, without changing portable SDK host logic.

### Acceptance scenario

1. Terminal A runs `./rudra explore` and displays the verified current workflow state.
2. Terminal B runs `./rudra workflow start`, or another Explorer presses **S**.
3. The host durably accepts and processes the requested command through the existing SDK, validates the transition, and commits through its owned SQLite persistence context.
4. Every connected Explorer receives a verified updated `RudraState` without needing a navigation key, manual reload, or process restart.
5. A simultaneous Start from two independent frontends cannot establish two unfinished workflows for the same trusted OS user. At most one distinct Start succeeds; the other receives the correct conflict/rejection outcome.
6. Stopping a workflow from either CLI or Explorer similarly updates all connected clients. Exiting Explorer leaves the committed workflow intact.

This epic is complete only when the scenario is proven with **separate operating-system processes**, not merely several observers in one test isolate.

## 2. Architectural decision and ownership boundaries

### 2.1 SDK-first host architecture and composition root

Rudra follows SDK-first application architecture and hierarchical component ownership.

- **SDK (`packages/sdk/`):** Owns application operations, domain semantics, workflow processing, state observation and portable host orchestration.
- **Communication (`packages/communication/`):** Owns reusable transport contracts, native communication implementations, connection and session lifecycles, and generic messaging infrastructure. It remains independent of the Rudra SDK, host application and persistence packages.
- **Host (`packages/host/`):** Selects and composes native identity, storage, owner exclusivity, inspection and lifecycle capabilities. It owns listener policy and delegates execution to RudraHost.
- **Frontends (`apps/cli/`, later Flutter clients):** Consume application-facing host capabilities and observe verified state.

RudraHost constructs its communication instance by default. The host supplies the enabled endpoint policy. Communication resolves registrations, activates endpoints and retains the resulting resources. Both support explicit substitution through contracts.

The SDK never imports concrete native host adapters. Native communication selection remains encapsulated within the communication package.

Application-specific message semantics and handlers belong to the host and domain SDK. Generic communication infrastructure remains unaware of those semantics.

Communication resource disposal must be confirmed before exclusive host ownership can be released. Failed execution and failed resource disposal are independently distinguishable.

One host retains one workflow application and one persistence context throughout its execution lifecycle.

### 2.2 Feature-first layout

```text
apps/cli/
  bin/rudra.dart
  lib/src/composition/
packages/
  sdk/lib/src/
    filesystem/
    workflow/
    state/
    host/
      runtime/
      platform/contracts/
  communication/lib/src/
    sessions/
    transport/
      contracts/
      macos/unix/
  host/lib/
    rudra_host.dart
    src/
      composition/macos/
      identity/macos/
      ownership/macos/
      lifecycle/macos/
      storage/macos/
  platform/macos/lib/src/
    filesystem/
    identity/
    resources/
  targets/
    contracts/
    inspection/lib/src/macos/
  persistence/sqlite/
```

The SDK supplies portable host execution and contracts. The reusable host
selects the platform at its composition boundary and groups native code by
capability. Host plugins and installation remain future capabilities.

### 2.3 Platform capabilities, feature plugins and registration

The SDK owns platform-agnostic capability contracts; native adapters supply their implementations. Required runtime infrastructure initially includes trusted identity, authenticated IPC/listener, storage/runtime paths and host-instance exclusivity. Optional capabilities can be contributed as **independent plugins**, such as launchd service management and power management on macOS.

The SDK should define an intentionally small plugin contract and registry. In conceptual terms:

```dart
// Illustrative only; exact signatures belong to 7A/7E.
abstract interface class HostPlatformPlugin {
  String get id;
  void register(HostPlatformRegistry registry);
}
```

- Multiple plugins may be registered for one platform; a plugin contributes a focused capability, not an alternate host application.
- Registry composition is explicit, deterministic and validated. Duplicate plugin IDs and conflicting exclusive capability providers must fail clearly; independent contributions coexist.
- Required host infrastructure can be supplied directly by composition. **Do not force foundational IPC or identity into optional plugins merely for uniformity.**
- Registration is declarative and must not open listeners, change power settings, install services, create persistence or perform other operational side effects.
- Activation/acquisition (for example, acquiring a prevent-sleep lease) and release must have explicit lifetime ownership. Availability alone does not imply a capability should be enabled.
- Plugins must not implement workflow transitions or business rules; those remain SDK application responsibilities.

The macOS feature layout separates `plugins/launchd` and `plugins/power` so adding one does not modify unrelated implementations or a monolithic `MacOsHostPlatform` class. `launchd` is the native service mechanism; automatic start on login is a setting/action the service-management capability may expose, **not automatically a separate plugin**.

### 2.4 Explicit installation contributions

Installation is a separate host feature, with native implementations within `install/`, with SDK-owned contracts and a validated contribution registry under `src/host/install/`. Its structure resembles plugin registration, but **installer steps are not runtime plugins**: they describe and perform setup or removal when the user explicitly requests it.

Possible macOS contributions include application/runtime directory provisioning, executable placement and a launchd agent configuration. Each step must have a stable identity, prerequisites, inspectable intended changes, idempotent or explicitly guarded execution, a verifiable result and a defined partial-failure strategy. Do not promise transactional rollback of external OS operations. Actual contract shapes remain a 7E design decision.

- **Register:** Make a capability or install step discoverable; never execute it.
- **Plan/inspect:** Validate prerequisites and report what would change before mutation.
- **Install/configure:** Perform requested steps through their owning platform implementations, with explicit authorization and truthful failure reporting.
- **Run:** Start the already-composed host listener/runtime; do not call installation implicitly.
- **Uninstall:** Explicitly remove only documented managed components. Never silently remove a user's workflow database, journal or audit evidence.

A `launchd` installation step should **reuse** the launchd service-management capability instead of reimplementing native commands. Similarly, a power plugin may expose an optional, releasable power assertion used by an explicit host operation; simply running Rudra does not imply that preventing sleep is appropriate.

Installing a host may create *service-related configuration and runtime paths* when authorized. It must not initialize absent **workflow persistence** or create a workflow. Connection, observation, construction and normal start must never silently install, enable, configure or uninstall an OS-managed service. Start-on-login and automatic restarts are user-directed configuration, not implicit behavior.

**Flutter is not required for the headless service.** Pure Dart supports the portable SDK runtime and executable; Flutter is a choice for future graphical clients.

### 2.5 Machine-wide persistence and per-user host ownership

Rudra maintains one authoritative application data directory
and SQLite database per machine.

Each trusted operating-system user may run at most one
Rudra host instance.

Each host owns:

- Its composed WorkflowRuntime and WorkflowApplication.
- SDK command processing through existing application contracts.
- Its SQLite/Drift persistence context and connection lifecycle.
- Its owner-scoped durable submission and workflow operations.
- Its post-commit notification and state observation context.
- Its connected frontend sessions and subscription resources.

Independent hosts access the same authoritative database.

Workflow history, submission resolution and unfinished-workflow
ownership remain scoped to trusted operating-system identities.

SQLite transactions, constraints, identity/version validation
and durable idempotency remain authoritative across independent
host processes.

Future filesystem reservations operate across all workflow
owners within the shared persistence domain.

Exclusive host ownership remains independent of persistence
location and communication endpoint configuration.

Official frontend application operations execute exclusively
through authenticated host connectivity.

Production frontend processes neither open workflow persistence
nor instantiate authoritative workflow processors.

No frontend-local execution fallback is permitted.

The persistence adapter remains in packages/persistence/sqlite.

Machine-wide persistence and transport-independent connectivity
are governed by ADR 0008.

### 2.6 Frontends remain thin consumers

A frontend may own navigation, terminal input, rendering, local selection, view models and explicit user-action handling. It communicates with the host through an **application-facing client contract** for supported operations and state observation.

A frontend does **not** call `WorkflowStateMachine` directly. It requests `WorkflowApplication` operations **through the host**, which uses the existing state machine internally. Neither SDK host coordination nor native host adapters reimplement lifecycle rules, outcome transitions, typed reducers, journal replay or safety policy.

Explorer's **S** and **X** actions and `./rudra workflow start|stop` must converge on the same host-side application operations. Feature-specific frontend actions remain independently registered. Generic terminal key decoding remains unaware of workflow semantics.

### 2.7 Existing SDK observation remains the inner boundary

`WorkflowCommitPublisher.publish()` is a **post-commit signal**. It is not a command-submission bus and does not precede database writes. Within the host, the existing SDK observation path remains:

```text
Explicit client command
  → Host application endpoint
  → WorkflowApplication / durable inbox / WorkflowProcessor
  → WorkflowStateMachine proposal and validation
  → WorkflowCommitter → atomic SQLite transaction
  → WorkflowCommitPublisher.publish() (after success)
  → WorkflowCommitSubscriber.watch()
  → WorkflowStateObserver + validated journal restoration
  → immutable RudraState
  → Host state stream → connected frontends
```

The host sends **verified application state**, not uncommitted proposals, raw frontend-replayed domain events or an accepted submission masquerading as a completed transition.

### 2.8 One process owner is not a new workflow lifecycle

A workflow persists independently of the host process, client connection, terminal or frontend. Starting/stopping the host never implicitly starts/stops a workflow. A host restart reconstructs the current workflow from the authoritative journal.

One host per trusted operating-system user per machine is **process and resource ownership**, not a new domain session. The current one-unfinished-workflow-per-user rule continues to be enforced by SDK/persistence, not merely by the host's request queue.

### 2.9 Unified authenticated application execution

Rudra has one frontend application execution model: authenticated
execution through RudraHost.

RudraSdk remains the single public application facade.

Its application services share one mandatory, SDK-owned
ClientConnection.

Connectivity is selected during explicit connection establishment.

Communication owns default native transport selection and
execution of explicitly configured transports.

Application services remain independent of transport selection
and native endpoint configuration.

SDK construction remains side-effect-free. Connection establishment,
replacement and closure remain explicit lifecycle operations.
Disconnected is a connection lifecycle condition, not an alternative
application execution mode.

FilesystemService and WorkflowService expose frontend-facing application
operations through feature-owned typed messaging contracts. RudraHost
coordinates authoritative execution through the corresponding SDK
application implementations.

FilesystemApplication owns filesystem inspection orchestration.
Concrete TargetInspector implementations are selected by host composition
and remain isolated behind existing target contracts.

Target identifiers identify configured filesystem environments.
The authoritative host validates requested target identities before
executing target-specific operations. Target-native paths retain their
original spelling and semantics across communication.

Read-only filesystem inspection requires an authenticated host connection
but remains independent of workflow existence and workflow persistence.
Inspection does not create workflows, initialize absent workflow storage
or authorize destructive execution.

Filesystem observations preserve successful entries, typed inspection
issues, nullable metadata and explicit completion semantics.
Communication failures remain distinct from incomplete filesystem
observations.

Communication retains bounded transport and request lifecycle guarantees.
Filesystem result transfer must respect those guarantees without silent
truncation or fabricated observations.

The SDK remains platform-agnostic. Native target inspection, trusted
identity resolution, communication mechanisms and service management
retain their existing adapter ownership boundaries.

Frontend-local application execution and persistence fallback are
prohibited following the 7D cutover.

This decision supersedes earlier provisions permitting independent
frontend-local filesystem inspection or frontend composition of native
target inspectors, including the corresponding historical composition
guidance in ADR 0004 and ADR 0005.

## 3. Target topology

```text
User A
    CLI / Explorer / Desktop
                |
        RudraSdk.connect()
                |
        Selected transport
                |
    Rudra Host A — Communication
                |
        WorkflowApplication
        FilesystemApplication
                |
      Persistence context A
                |
                +-------------------------+
                                          |
                                 Machine-wide SQLite
                                          |
                +-------------------------+
                |
      Persistence context B
                |
        WorkflowApplication
        FilesystemApplication
                |
    Rudra Host B — Communication
                |
        Selected transport
                |
        RudraSdk.connect()
                |
    CLI / Explorer / Desktop
User B

Each host retains exclusive per-user instance ownership.

Host composition supplies enabled endpoint configuration.
Communication resolves registrations and owns endpoint
activation and authenticated session execution.

Future machine-wide filesystem reservations coordinate
conflicting operations through shared persistence.
```

The host is a **new headless Dart application in the existing monorepo**. Do not put native service-management implementations inside the SDK or a second workflow engine inside the host. Any shared transport/client package must be justified by actual dependencies, not pre-created from a speculative diagram.

## 4. Local MVP boundaries

### Included

- A portable SDK host feature with necessary platform capability contracts and a small validated registration mechanism.
- `packages/host` as the native composition boundary for the shared SDK runtime.
- One macOS adapter-backed per-user host and one configured local persistence scope as the first verified implementation.
- Internally registered communication transports, initially
  using one enabled native Unix-domain socket listener.
- Default local client connectivity and explicit transport
  endpoint configuration.
- Explicit optional platform plugins and distinct install-step contributions, introduced only when needed by their slices.
- Local IPC for multiple CLI processes (Unix-domain socket is a leading design; verify support and security on each target platform before coding).
- Authenticated/trusted local owner resolution and socket/path permission controls.
- Application-facing **filesystem inspection**, **read current state**, **observe state**, **Start** and **Stop** operations, executed through authenticated host connectivity with typed results and errors.
- Shared host-side SDK processing/persistence and post-commit state distribution.
- Integration of existing CLI workflow commands and Explorer action/display paths.
- Safe initial subscription, disconnect, cancellation, reconnection/re-synchronization and host shutdown behavior.
- One authoritative machine-wide SQLite database, shared by
  independently owned per-user host persistence contexts.
- Exclusive host ownership per operating-system user,
  independent of storage and communication configuration.

### Deferred

- Fully implemented Windows and Linux host adapters/service installation; their **architectural compatibility is not deferred**.
- Optional power-management activation and additional plugin capabilities not needed by the 7A–7E acceptance scenario.
- Network exposure, pairing, remote authorization, TLS/WebSocket delivery and actual Android/web clients.
- Generalized background command scheduling, crash recovery workers or automatic filesystem cleanup.
- New workflow domain states, Pause, candidate planning/execution and destructive-operation gatekeeper changes.
- Durable cross-restart stream cursors or a full historical event-feed API; journal restoration remains authoritative.
- Multiple database backends or clustered/replicated hosts.
- Unrestricted arbitrary event submission from untrusted clients.
- Additional network transport implementations and
  composable authentication mechanisms.
- Machine-wide filesystem reservation implementation.
- Database tamper detection and stronger protection against
  deliberate external persistence modification.

**Offline behavior:** Until an explicit offline-capable contract is designed, a client unable to reach the host reports the host as unavailable. It shall not silently open SQLite or invent a verified `Workflow: NONE` state.

## 5. Correctness, concurrency and transport requirements

### 5.1 Competing Start requests

When two independent clients request Start at the same moment:

1. Both requests reach the host with distinct request identities/idempotency semantics.
2. Request execution is coordinated so the application can safely handle overlap; simple transport ordering is not itself the authority.
3. The SDK/persistence transaction and unique-owner constraints establish at most one unfinished workflow.
4. One distinct request may confirm a committed `WorkflowStartedEvent`; the competing request must produce the appropriate typed conflict/rejection, not a second workflow.
5. Both subscribed clients ultimately observe the same verified winner. Submission acceptance must never be rendered as committed Active.

A duplicate retry using the same idempotency identity must not create another workflow. Request loss near the commit boundary must be handled by checking durable resolution where supported, not by claiming failure or blindly resubmitting.

### 5.2 Initial state and update ordering

A newly connected client must receive an authoritative current `RudraState` followed by coherent committed updates **without a silent gap**. The host must coordinate subscription registration and initial restoration to avoid missing commits between the two.

Do not use `WorkflowSnapshot.version` as a global change counter: version is local to a workflow and cannot order **workflow A → none → workflow B**. If transport ordering needs a revision, use an explicit host-stream sequence and host instance/generation identity or another justified equivalent. Do not describe a volatile sequence as a durable journal cursor.

Rapid notifications may coalesce into a latest validated state; there is no guarantee that clients see every intermediate state. The durable journal remains the audit record.

### 5.3 Transport framing and extensible state representation

Define the minimal wire contract for correlation, operation results, typed errors, state snapshots, stream completion and protocol version/compatibility. Use bounded messages and explicit backpressure/error behavior.

The transport represents **SDK application semantics** and must accommodate registered feature-owned state slices later. Do not hardcode a permanent Start/Stop-only state model, transfer unchecked dynamic domain bags or make frontend clients reimplement the event replay engine. Decide codec ownership/registration at the appropriate composition boundary **before** implementation.

Portable framing and application-facing semantics belong above native transport adapters. Socket APIs, peer-identity calls, path naming and platform-specific service discovery belong below those contracts.

### 5.4 Disconnect, reconnect and failure

- A disconnected client releases its subscription resources; it does not stop a workflow.
- On reconnect or host restart, the client obtains **fresh validated state** before resuming updates. Old host generations/streams must not overwrite newer state.
- A failed read, broken stream, missing host or corrupted journal is an explicit unavailable/error condition, not verified absence.
- Errors during Explorer interaction must not leave terminal modes or cursor state unrestored.
- A host crash may leave durable accepted submissions unresolved; do not claim background processing or automatic recovery until implemented and tested.

### 5.5 Trust and process exclusivity

Trusted application ownership originates from the native
operating-system context and authenticated communication.

Frontend-supplied identity values are not authoritative.

At most one host instance may execute per operating-system
user on a machine.

Host ownership must be acquired independently of persistence
location and communication endpoint configuration.

Different operating-system users may run independent hosts
against the same authoritative machine-wide database.

Concurrent database initialization, schema compatibility
and transaction contention must be handled safely.

Owner-scoped application operations and existing persistence
integrity validation remain mandatory.

Native runtime directories and communication endpoints
retain appropriate user-scoped protection.

Local connectivity is enabled by default. Network listeners
require explicit configuration when implemented.

Deliberate external database modification remains outside
the initial cooperative execution threat model.

Official frontend application operations execute exclusively
through authenticated host connectivity.
### 5.6 Read-only and destructive-operation safety

Connecting, observing, rendering, navigating, quitting, cancelling and reading verified absence must not create an absent database or submit/process commands. Only explicit authorized Start may initialize workflow storage as currently designed. No filesystem cleanup occurs from host startup or subscription notifications. Existing append-only journal, quarantine, outbox, revalidation and execution-gatekeeper requirements from ADR 0006 remain intact.

## 6. Implementation slices

Slices are defined by **coherent responsibilities**, not file counts. Agree on interfaces and failure semantics before editing, verify each slice, then inspect the pushed commit.

### 7A — Portable SDK host runtime, native capabilities and composition

The original package split described in this slice was consolidated in
[7D.2.1](#7d21--architectural-consolidation).

**Goal:** A thin `apps/host` entrypoint composes and runs one long-lived SDK host/application/persistence context. It chooses native adapters without implementing OS-specific behavior; the portable host has no platform branches.

- Introduce `packages/sdk/lib/src/host/` with only the contracts and portable coordination actually needed by this slice; reuse `WorkflowApplication` and existing observation services.
- Define a minimal, validated registration/composition approach for native host capabilities, with optional plugin contributions isolated from required runtime infrastructure. Do not implement launchd/power plugins ahead of their need.
- Introduce the native macOS implementation under `packages/host/macos/`, including trusted identity, local IPC listener and exclusive-instance ownership as required. Each native implementation depends on SDK contracts.
- Add `apps/host` with a minimal executable and composition root: detect OS, select/inject native implementations, construct one long-lived runtime, workflow application and SQLite persistence owner, then call the SDK host lifecycle.
- Establish deterministic shutdown, connection/subscription cleanup and correct adapter resource disposal.
- Start only the host listener and necessary service-runtime resources; never install a launch agent or initialize workflow persistence merely by starting/observing.
- Introduce a minimal listener with real macOS security checks; defer the full RPC protocol to 7B and installer operations to 7E.
- Prove SDK host portability with fake platform contracts, and verify macOS-specific composition and permissions separately.

**Gate:** One explicitly started host accepts multiple local connections while owning one SDK application/persistence context. Startup, exclusivity, shutdown and missing-storage behavior are tested. No frontend cutover yet; no macOS branches in SDK host orchestration; no automatic host installation.

### 7A.4 — Communication infrastructure extraction

**Goal:** Establish an independently reusable communication package and hierarchical component ownership in accordance with ADR 0007.

- Extract portable transport contracts and connection lifecycle coordination into `packages/communication/`.
- Relocate native communication implementations and their feature-owned tests.
- Establish an independent communication package without dependencies on Rudra application, host or persistence packages.
- Introduce the Communication facade with internally constructed defaults and explicit contract-based substitution.
- Encapsulate native transport selection within the communication subsystem.
- Make RudraHost construct, maintain and own its communication instance.
- Remove listener construction, binding and disposal responsibilities from host application composition.
- Preserve trusted identity, authenticated connections, exclusive ownership and deterministic resource disposal.
- Verify default construction, explicit substitution, independent testing and fail-closed ownership behavior.

**Gate:** Existing authenticated IPC and concurrent session behavior remain verified. Communication is independently reusable and owns its internal components. Typed application messaging remains the responsibility of 7B.

This architectural realignment supersedes the earlier allocation of communication contracts and native IPC implementations to the SDK host and native host adapter packages.

### 7B — Host application command contract

**Goal:** Independent clients can invoke the same SDK operations through the host.

- Establish minimal request/response framing and typed error/correlation semantics above the native IPC adapter.
- Expose current-state read, Start and Stop through the existing `WorkflowApplication`.
- Coordinate concurrent host requests without weakening transaction-level checks.
- Preserve durable acceptance versus confirmed commitment and idempotency behavior.
- Test simultaneous competing Starts from separate client connections.

**Gate:** Concurrent Start yields at most one unfinished workflow and correct per-request outcomes, verified against real SQLite journal evidence.

#### 7B.1 — Typed communication infrastructure (complete)

Established reusable typed messaging infrastructure, including request and response registration, serialization, correlation and request execution.

Communication remains independent of Rudra application semantics. Transport implementations and application-specific message contributions retain their respective ownership boundaries.

#### 7B.2 — Typed application messaging contracts (complete)

Introduced application-owned messaging contributions for workflow establishment, termination, durable submission resolution and composite application state reading.

Operation identifiers, request correlation and durable submission identities remain independently owned concepts.

Composite state serialization uses registered feature-owned slice codecs. Application messaging does not introduce lifecycle transitions or persistence behavior.

#### 7B.3.1 — Durable idempotency and application resolution (complete)

Established one authoritative execution contract for explicit workflow Start and Stop operations.

- Start requires the configured target, original target-native root and idempotency key.
- Stop requires the intended workflow identifier and idempotency key.
- Durable acceptance precedes mutable workflow-state validation.
- Identical scoped operations recover their original durable submission identities and terminal resolutions.
- Conflicting key reuse returns a typed idempotency conflict without creating a replacement submission.
- Application outcomes are owned by the application feature rather than messaging.
- Resolution construction enforces mutually exclusive processing metadata.
- Persistence validates historical command compatibility, causation, correlation, ownership and journal evidence inside a consistent read transaction.
- Historical resolution is independent of the current unfinished-workflow projection.
- One WorkflowApplication serializes command processing, including explicit processing requests and operation-driven resolution.
- Failed processing releases the application processing lane without fabricating successful commitment.
- Business rejection and quarantine remain durable terminal resolutions.
- Existing CLI, Explorer and explicit host startup consumers use the new application contract.

**Verification:** Dedicated SDK tests and real SQLite integration tests cover concurrent retries, conflicting submissions, historical resolutions, interrupted acceptance, persistence reopening, durable rejection and quarantine recovery, journal uniqueness and commit notification counts.

**Boundary:** Application serialization applies to one retained application instance. Independent frontend processes do not yet share that instance. Transport-level recovery, authenticated request routing and competing independent client connections remain subsequent work.

**Implementation increments:**

- 7B.3.1A — Application outcome and resolution integrity: `72837bd6aa33e16fd408b9e3e53e4e0717348fa6`
- 7B.3.1B — Serialized idempotent application execution: `53b24b35348c5cd15957640c6f7dba1657a5b4ce`
- 7B.3.1C — Real SQLite recovery and concurrency verification.

#### 7B.3.2 — Authoritative host application request handlers (complete)

Bind registered application request contracts to the single WorkflowApplication retained by RudraHost.

- Register Start, Stop, durable submission-resolution and composite state-read handlers through feature-owned contributions.
- Route explicit operation identifiers and command parameters unchanged to the authoritative application.
- Return typed application outcomes through the existing communication contracts.
- Keep authenticated ownership in trusted host composition.
- Preserve the distinction between application outcomes and communication or infrastructure failures.
- Introduce no additional workflow processor, persistence owner or domain execution path.

**Gate:** Authenticated request dispatch invokes the retained application and returns its verified application outcomes.

**Implementation and verification:**

- Workflow and State messaging modules contribute local request handlers alongside their existing codec registrations.
- RudraHost assembles and freezes the application messaging configuration before communication resource acquisition.
- State serialization uses the immutable workflow runtime retained by the authoritative application.
- Communication authorization derives its trusted owner from that application.
- Explicit communication substitution receives the host-owned configuration through a factory.
- Application handlers verify authenticated peer ownership before accessing execution or persistence.
- Target-specific establishment validation remains the responsibility of trusted host composition.
- Submission-resolution queries preserve the non-initializing storage guarantee.
- Independent client codec configurations exchange typed requests and responses through real communication sessions, the retained application and actual SQLite persistence.

**Boundary:** Verification uses portable loopback transport connectivity. Native transport security remains independently tested. Competing client connections and interrupted response delivery are verified in 7B.3.3.

No changes to the generic communication infrastructure, workflow processing rules, state machine or database schema were required.

#### 7B.3.3 — Competing host clients (complete)

Verify simultaneous requests from independent authenticated client connections against one retained host application and SQLite persistence context.

**Gate:** Competing operations, identical retries and interrupted response delivery preserve the exact durable operation semantics established in 7B.3.1.

**Implementation and verification:**

- Independent authenticated client sessions invoke the same retained WorkflowApplication through feature-owned request handlers.
- Test-only commitment barriers establish overlapping durable acceptance without timing-dependent sleeps.
- Distinct competing Start operations produce one establishment and one durable ownership rejection.
- Identical concurrent Start and Stop operations recover their original submission identities and committed outcomes.
- Conflicting key reuse cannot replace an outstanding accepted command.
- Distinct competing Stop operations produce one terminal commitment and one durable rejection.
- Mixed Start and Stop operations preserve serialized execution and explicit workflow identity.
- Historical Stop retries cannot terminate a subsequently established replacement workflow.
- Disconnecting an originating client does not cancel an already admitted application operation.
- Interrupted response delivery and host lifecycle reopening preserve durable operation resolution.
- Independent client state queries observe the same authoritative committed workflow.
- Reopened SQLite persistence confirms exact committed journal references, original submission resolutions and valid unfinished-workflow ownership.

No production application, communication, persistence or domain changes were required.

**Boundary:** These application-level concurrency tests use independent communication sessions over controlled loopback transport. Host lifecycle reopening represents graceful termination and recreation of the host, rather than abrupt operating-system process termination.

Actual cross-process application acceptance, native endpoint integration, reactive state delivery and production frontend cutover remain part of the subsequent Epic 7 slices.

**7B completion:** The authoritative host command contract is implemented and verified. Application execution, typed request dispatch, idempotency, concurrent processing and durable recovery share one execution authority.

### 7C — Host state subscriptions and reconnection

**Goal:** The host distributes validated SDK application state to multiple clients.

- Reuse `WorkflowApplication.observe_state()` and the host-owned `publish()`/`watch()` context.
- Provide initial verified snapshot plus subsequent committed updates with no unreported startup gap.
- Define stream generation/ordering, bounded fan-out, cancellation, errors and reconnect re-synchronization.
- Keep transport representation extensible for future registered state slices.

**Gate:** Multiple independent client connections observe committed Start/Stop without manual refresh, including overlap with initial subscription and a reconnect after host restart.

#### 7C.1 — Authoritative bounded state publication

Establish a transport-independent SDK publication capability over one authoritative application observation.

- `StatePublicationSnapshot` associates immutable composite application state with a transient publication generation and positive revision.
- Publication revisions increase independently of domain workflow versions and durable journal sequences.
- `StatePublication` owns one authoritative observation and retains its latest verified publication.
- Subscription registration and initial publication admission share a synchronous coordination boundary.
- Each subscriber retains at most one admitted delivery and one pending latest publication.
- Intermediate publications may be coalesced while acknowledgment remains outstanding.
- Subscriber delivery failures terminate only the affected subscription.
- Configurable subscription capacity includes terminated subscribers whose admitted deliveries have not drained.
- Authoritative observation failure invalidates the entire publication generation and terminates its subscriptions.
- Termination notification remains independent of resource disposal completion.
- `WorkflowStateObserver` cancellation drains outstanding authoritative restoration before releasing its persistence dependency.
- Commit notification implementations must invalidate observation when they cannot report a committed change.

**Gate:** Independent subscribers consume ordered verified state from one authoritative observation. Slow consumers remain bounded, cancellation drains outstanding operations, missing storage remains uninitialized, and failed transactions produce no committed-change notification.

**Boundary:** Publication remains independent of communication sessions, native adapters and concrete persistence implementations. Host integration and remote delivery are introduced in 7C.2.

**Verification:** Completed and verified at
`b4ae44ee432c4c5bcbf4182fe4f66ed9f40d0caa`.

SDK and SQLite verification establish bounded publication,
independent subscriber lifecycles, authoritative observation draining
and silence following real transactional rollback.

#### 7C.2 — Authenticated state subscription messaging

Expose authoritative state publication through the existing bidirectional typed communication protocol.

- `StateSubscriptionMessagingModule` contributes independent subscription establishment, delivery acknowledgment and cancellation message contracts.
- Subscription serialization reuses the same registered application-state
  codecs as State Read. The version 1 read response carries the composite
  map directly. The version 1 delivery request uses the same map in
  `state` alongside `subscription_id`, `generation` and `revision`.
  The workflow-only map remains `{"workflows":{"current_workflow":null}}`
  for verified absence, with the existing snapshot representation used
  for an unfinished workflow. Peers must compose the same required fields.
- `StateSubscriptionHandlers` binds publication subscriptions to authenticated communication sessions.
- Each session retains at most one active or draining subscription.
- Subscription identifiers are client-assigned and scoped to the authenticated session.
- Initial delivery and subscription acceptance may overlap.
- The receiving client acknowledges the exact subscription identifier, publication generation and revision.
- Explicit cancellation drains admitted deliveries before permitting replacement admission.
- Session termination automatically cancels its retained subscription.
- Invalid acknowledgments and delivery failures terminate the affected session without invalidating healthy subscribers.
- `RudraHost` owns one authoritative state publication with a unique UUID generation.
- Initial publication follows explicit application startup operations and precedes session admission.
- Host readiness reports the initial verified publication without an independent restoration path.
- Authoritative observation failure terminates host execution.
- Communication termination and admitted-handler draining precede publication disposal.
- Exclusive host ownership is released only after communication, publication and persistence disposal have been confirmed.

**Gate:** Independent authenticated connections receive verified publications through the existing communication protocol. Subscription establishment, cancellation, disconnection and host shutdown preserve bounded delivery and hierarchical resource ownership.

**Boundary:** Integration tests use independently configured clients over real communication sessions and authoritative SQLite persistence. Production client-side state consumption, explicit reconnection and generation replacement are introduced in 7C.3.

No communication protocol, transport, workflow transition or persistence schema changes are required.

**Verification:** Completed and verified at
`e2c8b1b07d0e1af315b0ba960aca5f750bb31c7a`.

SDK and host integration verification establish authenticated
subscription delivery, independent subscriber lifecycles,
bounded fan-out and authoritative host observation disposal
through the existing communication protocol.

#### 7C.3 — SDK application connectivity and synchronization

Extend the existing `RudraSdk` public application facade with host-backed capabilities. Preserve the SDK-first architecture rather than introduce an independent public client facade.

##### Architectural decisions

- `RudraSdk` remains the single application-facing entry point for frontend consumers.
- The existing `WorkflowApplication` retains authoritative execution, processing and persistence coordination within RudraHost.
- Feature-owned SDK services translate application operations into the existing typed messaging contracts.
- One SDK-owned connection lifecycle serves all host-backed application capabilities.
- Communication retains ownership of native transport selection, authentication, individual session execution and generic messaging.
- Trusted endpoint resolution and expected peer identity originate from application composition.
- Connection establishment never installs, starts, enables or repairs an operating-system host service.
- All frontend application operations execute through an authenticated RudraHost connection.
- Read-only filesystem inspection is an operational safety property, not an independent SDK execution mode.
- Frontend-local filesystem execution and workflow persistence are prohibited following the unified execution cutover in 7D.
- Composite state observation preserves the existing `Stream<RudraState>` application contract.
- Remote subscription identities, generations, revisions and acknowledgments remain implementation details.
- Synchronization availability is represented independently of immutable domain state.
- Independent local observers share one remote subscription with bounded per-listener delivery.
- Reconnection establishes an independent communication lifecycle and retrieves fresh authoritative state.
- Interrupted application operations are never implicitly repeated.

##### 7C.3.1 — SDK connection lifecycle

Introduce the shared SDK connection lifecycle owner.

- `ClientConnectionSetup` resolves trusted endpoint configuration for each connection attempt.
- `ClientConnection` constructs and owns independent Communication instances.
- Standard application messaging codecs are assembled through existing feature-owned contributions.
- Explicit lifecycle operations serialize connection establishment, replacement and disposal.
- Connection replacement waits for confirmed previous resource disposal, including admitted-handler draining.
- Session termination immediately invalidates subsequent request admission when observed by the SDK.
- A terminal execution failure permits replacement only after successful resource disposal.
- `RudraSdk` exposes connection establishment, reconnection, availability and closure.
- Connection configuration and generic application request forwarding remain encapsulated beneath the public application facade.

**Gate:** Independently configured SDK instances establish, release and replace authenticated host connections without initializing workflow persistence. Unconfirmed resource disposal prevents replacement.

**Verification:** Completed and verified at
`213355e6f35a6e50db5c9209967e1f7554d39277`.

SDK and host integration verification establish independent
connection ownership, trusted configuration resolution,
explicit connection replacement, admitted-handler draining
and fail-closed resource disposal.

##### 7C.3.2 — Host-backed application capabilities

Expose host-backed application operations through the existing `RudraSdk` facade.

- `WorkflowService` provides target-bound Start, Stop and durable submission-resolution operations.
- `RudraSdk.workflows` retains one service instance across communication replacement.
- Workflow establishment uses the SDK's configured target without requiring consumers to repeat its identity.
- Application services borrow the shared SDK connection without owning its lifecycle.
- Existing typed messaging contracts translate application requests into authoritative host execution.
- Existing durable operation outcomes, rejection classifications, idempotency conflicts and submission receipts remain unchanged.
- Explicit retries preserve the original logical operation identity and request data within the same durable submission scope.
- Historical operation outcomes remain independent of current workflow state.
- Stop operations preserve their explicitly selected workflow identity.
- `RudraSdk.read_state()` performs a fresh authoritative composite state query.
- Unavailable communication and unsuccessful state restoration remain explicit failures rather than verified workflow absence.
- Read-only state and submission-resolution queries do not initialize absent persistence.
- Connection replacement and host recreation preserve access to durable application outcomes without implicitly repeating operations.

**Gate:** Independent SDK consumers perform Start, Stop, submission-resolution queries and verified state reads through the same authoritative host. Lost responses remain recoverable through explicit idempotent retries, including after host recreation.

**Boundary:** Reactive subscription consumption and synchronization availability are introduced in 7C.3.3. Production CLI and Explorer integration remains within 7D.

No changes to authoritative workflow processing, communication protocol or persistence schema are required.

**Verification:** Completed and verified at
`041f855c0712d7e736814422b9ea4dff41f7254f`.

SDK and host integration verification establish public workflow
operations, authoritative state queries, durable outcome recovery
and stable service identity across communication replacement.

##### 7C.3.3 — Reactive state consumption and reconnection

Complete the receiving side of authoritative application-state observation beneath the existing `RudraSdk` facade.

- `RemoteStateObserver` consumes verified host publications through the existing authenticated subscription messaging protocol.
- `RudraSdk.observe_state()` preserves the established `Stream<RudraState>` application observation contract.
- `RudraSdk.synchronization_status` and `observe_synchronization_status()` represent infrastructure availability independently of immutable domain state.
- Generic client connection lifecycle notifications coordinate feature-owned receiving handlers and session invalidation.
- Independent local listeners share one remote subscription over the SDK's existing authenticated connection.
- The first local listener initiates remote subscription establishment.
- Subscription acceptance and initial delivery may occur in either order; state becomes available only after both have been validated.
- Delivery acknowledgments identify the exact subscription, publication generation and revision accepted by the receiver.
- Publication revisions must advance within a subscription and may not regress when establishing a new subscription within the same observed generation.
- A newly authenticated session may establish a different authoritative publication generation.
- Previously replaced sessions cannot modify current observation or invalidate a newer connection.
- Independent local listeners retain at most one pending latest state while paused.
- Local rendering and paused listeners do not delay remote acknowledgment or communication resource disposal.
- Cancelling the last local listener retires remote observation and drains the subscription before replacement admission.
- Valid outstanding deliveries during cancellation are acknowledged without exposing retired state.
- Communication interruption and synchronization failures terminate affected state observations with an explicit error.
- Explicit reconnection establishes fresh communication and permits a fresh observation; terminated observations are never implicitly revived.
- Synchronization status observers remain available across connection replacement and terminate when the SDK permanently closes.
- Reconnection and observation never implicitly resubmit application operations or initialize absent workflow storage.

**Gate:** Independent SDK consumers observe real committed Start and Stop operations without manual refresh. Controlled protocol tests establish handshake reconciliation, bounded paused delivery, cancellation ordering, stale-session rejection, generation reconciliation and initial-delivery deadlines. Host integration verifies independent SDK observation, shared local subscription delivery, explicit reconnect and restoration after host recreation.

**Boundary:** Production CLI and Explorer integration remains within 7D. Native process lifecycle, service installation and cross-process acceptance remain within 7E.

No changes to the communication protocol, authoritative workflow processing or persistence schema are required.

**Verification:** Completed and verified at
`96e10c3ac1391f1d3dd2da71f04202c9425629b3`.

SDK and host integration verification establish authoritative
remote state observation, independent bounded local listeners,
subscription handshake reconciliation, explicit reconnection,
session replacement isolation and synchronization availability
independent of domain state.

**Architectural refinement:** Review following completion of 7C.3.3
identified unnecessary dual-mode SDK composition. Independent
frontend-local filesystem inspection is superseded by the unified
authenticated host execution architecture defined in 7D.

Existing connection lifecycle, workflow application and reactive
state observation contracts remain the foundation of that architecture.

##### Migration boundary

Rudra remains pre-release. Superseded interfaces and implementations may be replaced directly without temporary compatibility layers.

Every completed implementation increment must remain internally coherent and pass its verification gate.

Production frontend migration may include necessary composition changes earlier than originally planned when doing so avoids disposable intermediate architecture.

Production CLI and Explorer host integration remains primarily within 7D. Native service installation and process-level acceptance remain within 7E.

### 7D — Unified application execution and reactive frontend cutover

**Goal:** Establish authenticated host execution as the sole frontend
application execution model, remove frontend-local execution and
persistence ownership, and integrate authoritative reactive state
observation into Explorer.

#### 7D.1 — Unified SDK execution architecture

RudraSdk requires trusted host connection configuration and owns one
non-nullable ClientConnection shared by its application services.

Read-only filesystem inspection remains a safety property of filesystem
operations rather than an independent SDK execution mode.

##### 7D.1.1 — Filesystem messaging contracts

- Introduce feature-owned typed filesystem messaging contracts.
- Preserve existing DirectoryListing, InspectionIssue and target
  filesystem contracts across serialization.
- Preserve nullable metadata, filesystem identity, permissions,
  timestamps, enumeration ordering and target-native path spelling.
- Establish bounded result-transfer semantics compatible with existing
  communication frame limits and request deadlines.
- Reject malformed payloads without fabricating filesystem observations.
- Introduce feature-local serialization and protocol tests.

###### 7D.1.1A — Filesystem observation serialization

Introduce reusable feature-owned codecs for filesystem entries
and typed inspection issues.

- Preserve original target-native paths and entry classifications.
- Preserve nullable metadata, filesystem identities and permissions.
- Preserve canonical UTC timestamps with microsecond precision.
- Reject malformed, incomplete or unexpected representation fields.
- Verify representations through JSON round-trip tests.
- Retain existing filesystem domain constructors and invariants.

**Verification:** Completed and verified at
`4ce415d00186252079b71d1cbe7b6256c873b87a`.

Filesystem entry and inspection issue codecs preserve target-native
paths, typed observation classifications, nullable metadata,
filesystem identities, permissions and canonical UTC timestamps.

Feature-local JSON round-trip tests establish representation fidelity
and malformed payload rejection.

###### 7D.1.1B — Bounded filesystem messaging

Introduce typed filesystem operation messages using the existing
application messaging registration infrastructure.

Directory listings may exceed the communication frame limit.
Transfer bounded observations belonging to one logical inspection
and reconstruct the existing DirectoryListing result within the
frontend-facing filesystem service.

The filesystem messaging protocol uses pull-based bounded observation
transfer over the existing authenticated request-response infrastructure.

- The client allocates an opaque, session-scoped inspection identifier.
- Opening an inspection establishes admission independently of
  observation delivery.
- Each subsequent request advances the retained lazy enumeration.
- Batch sequences begin at one and advance monotonically.
- Concurrent advancement of one inspection is prohibited.
- Successful entries and typed inspection issues retain their
  respective observation ordering.
- Non-terminal batches contain at least one observation.
- Terminal batches explicitly establish complete or incomplete
  inspection status across the entire logical operation.
- Each batch contains at most 128 combined entries and issues.
- The version 1 batch payload has a canonical UTF-8 JSON ceiling
  of 256 KiB, leaving headroom under the standard communication
  frame configuration.
- An individually oversized observation causes explicit failure
  rather than truncation.
- Cancellation confirms retirement of session-owned inspection
  resources.
- Session termination retires all associated inspections.
- Failed application requests are never implicitly repeated.

The public FilesystemService.list() operation retains its existing
Future<DirectoryListing> result contract.

The existing native lazy enumeration and cancellation machinery
remain the foundation of authoritative incremental inspection.
Explorer viewport management remains independent of communication
batching.

Actual inspection ownership, admission capacity, idle expiration,
per-request work budgets, cancellation coordination and native
resource disposal are implemented within 7D.1.2.

Client-side batch validation, ordered accumulation and final result
reconstruction are implemented within 7D.1.3.

Transport interruption or resource exhaustion must never be
represented as successful or partially successful filesystem
inspection.

**Gate:** Filesystem observations can be transferred through typed,
bounded messaging contracts without information loss or silent
truncation.

##### 7D.1.2 — Authoritative filesystem application

- Relocate existing filesystem inspection orchestration into
  FilesystemApplication.
- Preserve existing enumeration, per-entry inspection, partial failure
  and completion semantics.
- Introduce feature-owned filesystem messaging registration and request
  handlers using the existing application messaging infrastructure.
- Require authenticated peer authorization and validate the requested
  target before inspection.
- Compose native TargetInspector implementations at the host application
  composition boundary.
- Preserve portable SDK execution and existing target adapter packages.
- Verify filesystem execution through the actual host communication
  lifecycle.

Filesystem inspection remains independent of workflow existence.
Inspection does not initialize absent workflow persistence or publish
workflow state changes.

Implementation proceeds through the following coordinated increments:

- 7D.1.2A — Extract lazy filesystem observation production and
  bounded inspection advancement.
- 7D.1.2B — Directly replace frontend-local filesystem execution
  with host-backed FilesystemService and mandatory SDK connectivity.
- 7D.1.2C — Establish authenticated host inspection ownership,
  resource limits, expiration, cancellation and native composition.

Filesystem inspection resource ownership is established independently
of durable workflow processing.

Initial host resource policy:

- At most four active or draining inspections per authenticated session.
- At most 32 active or draining inspections across the host.
- Idle inspections expire after 30 seconds.
- Admitted advancement expires after 20 seconds.
- Batch production uses a one-second cooperative work budget.
- Resource capacity remains reserved until disposal is confirmed.
- Cancellation of an absent inspection confirms its absence within
  the requesting session.
- Failed disposal prevents confirmation of host resource release.

Expiration initiates cancellation. Native filesystem operations that
cannot be interrupted may delay actual resource disposal.

Native filesystem adapters are selected exclusively at host application
composition after the coordinated frontend cutover.

Multi-request filesystem operations retain one authenticated session
throughout their execution. Connection replacement invalidates the
original inspection rather than transferring it to a new session.

Rudra remains pre-release. Superseded execution implementations
are replaced directly. Intermediate source incompatibilities are
permitted during the coordinated implementation of 7D.1.2 and
7D.1.3.

Existing consumers and tests are migrated to the final architecture
without temporary delegation, compatibility constructors or
frontend-local execution adapters.

Full workspace verification is required upon completion of the
coordinated cutover.

**Gate:** Authenticated host requests execute filesystem inspection
through the configured target adapter and return faithful observations,
including partial failures, without modifying workflow persistence.

##### 7D.1.3 — Unified SDK and mandatory frontend composition

- Make ClientConnectionSetup mandatory for RudraSdk.
- Retain one non-nullable ClientConnection and remove conditional
  connection composition and _require_connection().
- Compose FilesystemService and WorkflowService unconditionally.
- Replace frontend-facing filesystem execution with host-backed
  application requests.
- Remove TargetInspector injection from the public SDK constructor.
- Preserve target-bound application services and their identities across
  connection replacement.
- Preserve explicit connection establishment, reconnection and disposal.
- Migrate affected frontend composition and application operations
  within this increment where required for architectural coherence.
- Remove obsolete standalone SDK execution tests and replace them with
  connected execution verification.
- Remove frontend-local native filesystem execution and workflow
  persistence rather than introduce compatibility adapters.

Disconnected and unavailable SDK instances reject application operations
through the existing connection admission boundary. Local
synchronization availability observation remains independent of
connection availability.

Transport configuration encapsulation precedes production frontend
composition migration.

Implementation proceeds through the following coordinated increments:

- 7D.1.3A — Authoritative filesystem execution, SDK and host
  test migration and verification.
- 7D.1.3B.1 — Concrete transport configuration ownership and
  parameterless communication execution.
- 7D.1.3B.2 — Mandatory configured transport resolution within
  SDK and host composition.
- 7D.1.3C — Production frontend composition migration and removal
  of frontend-owned persistence and native filesystem inspection.

Concrete transports retain immutable endpoint and authentication
configuration. Portable transport and communication execution
contracts remain independent of native endpoint representations.

Communication requires explicit transport injection. Implicit
platform selection is removed from the communication subsystem.

Transport implementations remain responsible for authenticating
remote peers against trusted configuration. Host application
authorization retains its existing trusted ownership boundary.

The existing operating-system identity representation remains
in use. Future remote identity mapping requires a separately
defined authentication and authorization policy.

Existing communication protocol, correlation, session execution
and resource disposal guarantees remain unchanged.

SDK connection resolution returns a configured authenticated
Transport for each explicit connection attempt.

ClientConnection retains responsibility for connection admission,
replacement, invalidation and confirmed resource disposal.

Native endpoint configuration validation and remote peer
authentication belong to the configured transport implementation.

RudraHost receives configured transport connectivity at construction.
Host runtime execution remains independent of endpoint configuration.

Host application composition resolves trusted identity and canonical
application scope, acquires exclusive ownership, and only then
constructs its configured transport.

Failed transport resolution releases acquired host ownership without
initializing persistence or acquiring communication resources.

Communication substitution factories receive the configured transport
alongside validated application messaging registries.

Host-side application authorization continues verifying authenticated
peer identity against trusted application ownership.

Session-bound application requests cannot migrate to replacement
communication sessions.

#### Architectural revision

7D.1.3A, 7D.1.3B.1 and 7D.1.3B.2 established authoritative
filesystem execution and encapsulated transport configuration.

Subsequent architectural review established machine-wide
persistence, independent per-user host ownership and internal
Communication transport registration under ADR 0008.

The mandatory ClientConnectionSetup, HostTransportFactory
and concrete transport injection requirements represent
completed intermediate architecture rather than the final
production connectivity contract.

The previously proposed 7D.1.3C frontend cutover is superseded.

The production frontend cutover in 7D.2 uses the 7D.1.4 connection and persistence contracts.

**Gate:** Independent SDK consumers execute filesystem and workflow
operations through one authoritative host. Unavailable communication
never activates frontend-local execution.

#### 7D.1.4 — Machine-wide persistence and communication realignment

**Goal:** Establish the ownership and connectivity boundaries defined in ADR 0008 before completing the production frontend cutover.

**Implementation record:** The macOS host acquires its UID-scoped Darwin lock
before resolving storage or starting Communication. The lock retains a stable
pathname and stays held until resource disposal is confirmed. The production
host resolves `rudra.sqlite` under the machine-wide application support
directory. Each host creates its own SQLite and notification context scoped
to the trusted effective UID.

SQLite keeps schema version 5. The file executor opens WAL with FULL
synchronization and a five-second busy timeout. Schema creation or upgrade and
the schema version are committed under one `BEGIN IMMEDIATE` transaction. Drift
native transactions acquire the writer lock before any reads in a durable
operation. This avoids read-to-write snapshot upgrades. The adapter retries only
busy journal-mode setup before admitting operations. Production requires
administrator-provisioned WAL mode. SQLite retains the WAL and SHM across
ordinary closes. The schema, journal checks, durable idempotency and existing
owner-scope predicates remain in the persistence adapters.

Communication registers the macOS Unix transport and selects it by default.
Configured listener sets activate before session admission and roll back on
partial activation failure. Incoming and outgoing connections authenticate
native peers as the effective UID. `RudraSdk()` constructs one inactive
connection owner and stable services. `connect()` uses native defaults, and
`connect(ConnectionParams(transport: MacOsUnixTransport(socket_path: path)))`
selects a configured endpoint. Reconnection reuses the last selection unless
explicitly replaced. Filesystem requests remain pinned to their admitted
session until completion or cancellation.

[Host invocation, provisioning and SDK examples](../DEVELOPMENT.md#running-the-macos-host)

##### 7D.1.4A — Machine-wide persistence and exclusive host ownership

Establish one authoritative machine-wide persistence domain while retaining independent user-owned host execution.

This work was implemented in the following increments:

###### 7D.1.4A.1 — Native resource configuration and host ownership

- Establish platform-defined machine-wide application storage.
- Establish protected per-user native runtime resources.
- Make HostOwnershipProvider responsible for per-user instance ownership independently of persistence configuration.
- Remove persistence-directory-based host ownership contracts.
- Preserve native kernel-managed ownership and automatic release upon process termination.
- Reject competing host instances before acquiring application or communication resources.
- Remove production persistence directory overrides.
- Retain isolated resource configuration through test composition.
- Verify unavailable, invalid and insufficiently provisioned native resource behavior.

###### 7D.1.4A.2 — Shared SQLite persistence

- Configure every production host to use the same authoritative SQLite database.
- Preserve independently owned persistence connection lifecycles.
- Preserve trusted owner-scoped submission namespaces, history restoration and workflow processing.
- Audit existing inbox, rejection, quarantine, history, projection and submission resolution queries for cross-owner isolation.
- Verify safe concurrent database initialization and schema compatibility.
- Verify SQLite transaction contention and multi-process execution.
- Establish the shared database and auxiliary-file permission requirements.
- Preserve non-initializing read behavior and durable workflow outcomes.
- Retain existing per-host post-commit notification ownership.
- Reserve the shared transactional persistence domain for future machine-wide filesystem reservations.

**Gate:** Different trusted operating-system users can execute independent host lifecycles against the same database without violating workflow ownership, submission isolation or persistence integrity. Competing host instances belonging to the same user are rejected.

##### 7D.1.4B — Internal communication transport architecture

- Make Communication responsible for internal transport registration and default selection.
- Establish deterministic activation and disposal of enabled listening transports.
- Preserve explicit transport selection for client connections.
- Encapsulate native endpoint defaults within concrete transport implementations.
- Support explicit socket endpoint overrides.
- Keep socket endpoint configuration independent of exclusive host ownership and application persistence.
- Remove concrete transport selection from RudraHost and host application composition.
- Remove HostTransportFactory.
- Preserve transport substitution through appropriate testing contracts.
- Retain existing native peer credential verification and application authorization.
- Preserve framing, typed messaging, bounded sessions and admitted-handler draining.
- Implement only native Unix-domain socket connectivity on macOS.

Additional transports and composable authentication mechanisms remain deferred.

**Gate:** Communication establishes default and explicitly configured authenticated connectivity through the same session infrastructure. Host execution remains independent of concrete transport implementations and endpoint configuration.

##### 7D.1.4C — SDK connection API simplification

- Remove mandatory ClientConnectionSetup.
- Configure connectivity during explicit connection establishment.
- Delegate default transport selection and explicit transport execution to Communication.
- Preserve one non-nullable SDK-owned ClientConnection.
- Preserve stable filesystem, workflow and state observation services.
- Preserve target validation and authoritative application operation contracts.
- Preserve connection admission, replacement and confirmed resource disposal.
- Preserve session-bound multi-request filesystem execution.
- Preserve explicit unavailable-connection behavior.
- Prevent implicit application operation retries.

The public SDK connection contract supports default native connectivity and explicitly selected configured transports.

The SDK exposes `connect([ConnectionParams])` and `reconnect([ConnectionParams?])`.

**Gate:** Independent SDK consumers establish authenticated connections without knowing the host persistence location, native endpoint conventions or trusted native identity resolution mechanics.

##### Coordinated migration boundary

Rudra remains pre-release.

Superseded contracts are replaced directly without temporary compatibility constructors, delegation layers or duplicate execution architectures.

Intermediate source incompatibilities are permitted during the coordinated implementation.

Affected tests are migrated to the final contracts within their respective increments.

Full workspace verification is required after production frontend cutover.

#### 7D.2 — Production frontend cutover completion

- Establish default authenticated connectivity through the
  public RudraSdk connection API.
- Keep native endpoint resolution, transport selection and
  trusted peer identity mechanics encapsulated.
- Ensure filesystem commands, workflow commands, Welcome and Explorer
  consume the connected RudraSdk application facade.
- Route workflow Start and Stop through the same SDK application
  operations regardless of frontend entry point.
- Consume the machine-wide persistence and per-user host
  architecture established in 7D.1.4.
- Remove remaining frontend-local persistence composition, native
  target inspection composition and obsolete dependencies.
- Verify application connection ownership, unavailable-host behavior
  and resource disposal across command execution.
- Preserve non-operational CLI commands without requiring unnecessary
  host connectivity.

**Implementation record:** The CLI starts one authenticated SDK lifecycle for
Welcome, List, Workflow Start, Workflow Stop or Explorer after command argument
validation. Help, About, invalid usage, development tools and host management
remain host-independent at client connection time. Foreground startup restores
state. The former startup workflow flag was removed so production Start always
uses the authenticated SDK command. Stop submits the identity
read from the authoritative host, so a replacement workflow cannot be stopped
by a stale selection. Explorer keeps explicit refresh and restores terminal
state before SDK disposal. The frontend-local workflow composition and its
production SQLite and macOS inspector dependencies were removed. The build
uses a Dart CLI bundle to include the host's SQLite native library.

**Verification evidence:** Isolated macOS processes confirmed native peer
authentication, per-user lock contention across alternate socket and database
paths, competing Start outcomes, filesystem listing, independent Stop,
forced host termination and durable restoration. Synthetic trusted identities
in independent processes initialized and committed against one SQLite file.
The production `/Library/Application Support/Rudra` layout was left untouched.
Distinct native accounts have yet to verify shared-directory access and SQLite
auxiliary-file permissions end to end. That portion of the 7D.1.4A gate remains
open.

Workspace verification on 27 November 2026 passed `dart pub get`,
`./rudra verify all`, `./rudra build`, and `git diff --check`. The eight runnable
suites passed 1,514 tests. Two unsupported-platform tests were skipped on macOS.
The workspace root and macOS layout package have no standalone test suites.
The production bundle passed its help and command-registration smoke check.

**Gate:** Official production frontend application operations execute
through the configured authenticated host, and frontend processes
neither open workflow persistence nor execute native filesystem
inspection.

#### 7D.2.1 — Architectural Consolidation

**Baseline:** `8aecbc28d70b1b4cfd049b354028ac9435f8c0e0`.

The `rudra_host` package now owns reusable composition and native host
capabilities under `packages/host`. It supersedes the earlier split between
`apps/host` and `rudra_host_macos`. The foreground CLI entrypoint delegates
to this package. The portable SDK retains `RudraHost`, application services,
authorization and state publication. The macOS inspection adapter now lives
under `rudra_target_inspection` with portable contracts in their own package.

Transport implementations publish registrations with inactive construction
factories. The standard registry registers `MacOsUnixTransport.registration`.
A host supplies its enabled listeners through `TransportConfiguration` and
can describe an explicit Unix socket with `MacOsUnixTransport.endpoint()`.
Default policy enables only native local connectivity. Communication resolves
the full list before binding and owns listener and session disposal.
`RudraSdk().connect()` keeps native defaults, and explicit
`ConnectionParams` and reconnect selection remain supported. Socket location
preserves the same trusted ownership and storage domain.

The SDK and request payloads require no client-supplied target identifier.
The host returns its authoritative target on filesystem inspection admission
and attaches it to workflow creation at the application boundary. The
filesystem open request and response and the workflow Start request use
version 2 wire identifiers. Workflow identities, persisted events and SQLite
schema retain their existing target representation.

`rudra_platform_macos` exports shared effective-UID, runtime path and Darwin
metadata primitives. Ordinary inspection uses native `lstat`, and protected
host and transport resources use its extended variant to read metadata and ACL
presence together. Ownership, storage validation, endpoint policy and
inspection orchestration live in the respective capabilities. Storage retains
the system group utility for Directory Services semantics. Unix peers continue
to authenticate through their native credentials.

`compose_product_cli()` registers features and owns the invocation SDK.
Feature compositions assemble their components. Explorer loads verified
workflow state before terminal creation, uses the workflow feature's
registered actions, and refreshes explicitly. Terminal restoration precedes
SDK disposal. Stop uses the workflow identity selected from verified state.

**Verification on 27 November 2026:** `dart pub get`, `./rudra verify all`,
`./rudra build` and `git diff --check` passed. Eight suites passed 1,527 tests
with zero failures. Two non-macOS cases were skipped, and the workspace root
has no test suite. Focused coverage includes opted-in listener activation,
rollback, host-supplied target identity, native ACL and link validation, and
Explorer composition with a borrowed SDK. The arm64 production executable
passed help, About and command-registration checks. The bundled SQLite 3.54.1
library loaded and executed SQL against an in-memory database.

**Acceptance:** The isolated process tests exercise native authenticated IPC,
exclusive ownership across endpoint overrides, competing Start commands,
host-backed inspection, Stop and durable restart. The real multi-user
permissions gate remains open. The tests use isolated paths and write no
production Rudra resources.

#### 7D.3A — Frontend MVC and composition simplification

**Baseline:** `d43261f90f2fee96a8ef7b4b35f1a6157de4f6ed`.

Explorer now borrows the authenticated SDK and loads verified `RudraState`
during controller initialization, before terminal creation. The controller owns
navigation, viewport state and registered action dispatch. It reads a fresh
verified snapshot after each successful action. The terminal runner decodes
input, forwards keys sequentially, supplies the available rows and renders
immutable view models. Terminal restoration precedes disposal of the SDK by
the enclosing CLI invocation.

Product composition shares `ProductSdkComposition` with the SDK-backed feature
compositions and registers `WorkflowExplorerContribution` explicitly. Workflow
owns its Start and Stop actions and its status and shortcut text. Stop uses the
same SDK snapshot used to render the workflow identity, so an external change
can cause a durable stale-identity rejection. Navigation remains read-only,
through the public SDK filesystem service.

The single status row and shortcut row accept contributed display text through
the existing Explorer registry. One-shot commands and interactive Explorer
share general CLI and rendering contracts and compose their own components.

**Verification on 27 November 2026:** Dependency resolution, workspace format
and analysis, all eight test suites and the macOS arm64 production build passed.
The test run passed 1,527 tests with zero failures and two non-macOS cases
skipped. The workspace root has no test suite. The native host and independent
CLI processes ran against isolated resources. Focused coverage verifies stale
Stop identity, sequential dispatch and SDK disposal after terminal restoration.
Real macOS multi-user permissions remain an open acceptance gate.

#### 7D.3B — Reactive Explorer integration

**Implementation:** `0b806f37280d3b3c958963903217497b51cfe0a2`.

Explorer consumes authoritative application state through
RudraSdk.observe_state() and observes synchronization availability
through the public SDK.

The controller owns navigation, interaction admission, observation
subscriptions and presentation preparation. The runner owns terminal
input, serialized operation execution, rendering and termination.

The controller retains the latest verified application snapshot and
the snapshot incorporated into the last successful render.

Registered actions require these snapshots to match. An intervening
state change rejects the interaction locally and requests renewed
user input. Admitted operations retain their explicit workflow
identity and remain subject to authoritative host validation.

Ordinary keyboard input is discarded while an asynchronous operation
is executing. Termination stops further admission and allows the
admitted operation to settle.

Presentation invalidations are coalesced. Rendering never overlaps
another render or an admitted asynchronous operation.

Successful workflow actions await updated authoritative observation
before further feature actions are admitted.

Unavailable synchronization is distinguished from verified workflow
absence. Explorer retains its directory presentation while disabling
host-dependent interactions.

Controller-owned observations are cancelled during disposal.
Terminal restoration precedes product-owned SDK disposal.

**Manual acceptance on 27 November 2026:**

- Two independent Explorer processes connected to one isolated host.
- Workflow Start and Stop initiated from either Explorer were
  reflected in both presentations.
- An independent CLI workflow command updated both running Explorers.
- No frontend-local persistence or execution fallback was introduced.

**Verification:** CLI verification passed. Subsequent developer-confirmed
verification of the accepted 7E.1B baseline includes this implementation.
Separate historical production build confirmation for 7D.3B was not
recorded.

Automatic filesystem change observation is deferred.
Native installation, managed service lifecycle and real multi-user
permission verification remain within 7E.

### 7E — Platform plugins, explicit installation and end-to-end verification

**Goal:** Finish the smallest usable macOS-managed service lifecycle through SDK-owned plugin and installation contracts, then prove the complete cross-process acceptance scenario without macOS-specific logic in the SDK host runtime.

- Define the **necessary** SDK host plugin/installation contribution contracts and registries, including duplicate/conflicting capability rejection, prerequisites, plan/inspect behavior, explicit execution and resource lifetime. Do not introduce a generalized installation engine beyond verified requirements.
- Implement a focused `packages/host/lib/src/plugins/launchd/macos/` capability; introduce other plugins (such as `power/`) only with a concrete use case, not merely to populate the proposed tree.
- Implement `packages/host/lib/src/install/` as feature-owned installation steps, initially for the executable, required directories and per-user launchd configuration, reusing the launchd service manager rather than duplicating OS commands.
- Expose explicit install/verify/uninstall or configure actions through `packages/host` composition and the SDK-defined installation contract. Registration and `host.run()` must never install, enable, disable or remove services.
- Separate installed, enabled and running status. Explicitly document automatic login startup, disable/uninstall semantics, retained workflow data and partial installation failures; verify safe no-op/idempotent repeat behavior.
- Run multi-process concurrency, lifecycle, restart/reconnect, permission, terminal-restoration, install/verify/uninstall and missing-storage tests; test optional plugin/installer registration with synthetic SDK fixtures.
- Make service-unavailable and startup-conflict behavior explicit, and update architecture and usage docs only after verification evidence exists.

**Gate:** A deliberately configured macOS installation can run the two-terminal acceptance scenario; host restarts and client reconnects recover truthful state, no duplicate workflow commits occur, installer operations never modify workflow history, and the SDK host core remains portable. Native Windows/Linux support remains separately scoped.

#### 7E.1A — Platform plugin contracts and registry

**Implemented and developer-verified:** `9847e61`.

The portable SDK exposes HostPlatformPlugin,
HostPlatformRegistration and HostPlatformRegistry.

Plugins contribute inactive capability implementations through
restricted registration scopes. Capabilities are indexed by their
declared contract types.

The completed registry is immutable. Duplicate plugin identifiers,
conflicting capability providers and reuse of closed registration
scopes are rejected.

Registration and capability resolution perform no operational
activation. Native composition retains responsibility for
selecting and consuming platform capabilities.

#### 7E.1B — Portable installation contracts and orchestration

The portable SDK defines independently contributed installation
steps, immutable inspection plans and explicit execution results.

HostInstallRegistry validates step identities and prerequisites,
rejects cyclic dependencies and establishes deterministic
execution ordering.

HostInstaller provides read-only planning and verification,
explicit installation and reverse-order uninstallation.

Execution performs preflight inspection, immediate reinspection
before mutation and verification after each applied change.

Blocked preflight prevents mutation. Execution failures stop
subsequent steps and retain explicit partial-completion evidence.
Previously completed operations are not rolled back.

Native implementations retain responsibility for resource
ownership, permission validation, cross-process coordination
and preservation of workflow persistence.

Plugin registration and installation orchestration remain
independent. Native composition injects required capabilities
into the installation contributions that consume them.

No changes to RudraHost execution, communication, workflow
processing or persistence ownership are required.

**Implemented and developer-verified:**
`3aa080b3041784ad06cfcbf9cbce087e45ddca0b`.

The developer confirmed successful local verification and pushed
the accepted implementation.

#### 7E.2A.1 — Native installation coordination

The existing Darwin file locking implementation is shared through
rudra_platform_macos.

DarwinFlock supports shared and exclusive acquisition, explicit
creation policies and nonblocking contention reporting through the
existing native open binding.

MacOsInstallationOwnership establishes a persistent administrator-owned
coordination file outside the managed Rudra data directory.

Host execution requires shared ownership. Installation requires
exclusive ownership. Independent hosts may retain shared ownership
concurrently.

The coordination file is retained across lease release and resource
uninstallation. Kernel ownership is released by descriptor disposal
or process termination.

First-use creation requires the configured administrator identity.
Existing unsafe resources are rejected without repair. Shared
acquisition never creates resources.

Existing per-user host ownership semantics remain unchanged.

Native installation ownership is not yet activated by production
composition. Activation follows implementation of the native
provisioning path.

Initial migration requires all hosts predating installation
coordination to be stopped.

Native tests use isolated temporary resources and independent
processes without requiring administrator privileges.

**Implemented and developer-verified:**
`7da5e34a445d6bd0190d99a459022312848d5d1e`.

The developer confirmed successful local verification and pushed
the accepted implementation.

#### 7E.2A.2 — Authorized group and membership

The macOS platform package provides DarwinDirectoryServices
for explicit native account resolution, group inspection,
group creation and membership modification.

Native operations use absolute macOS executable paths and
individual process arguments without a shell intermediary.

No additional native bindings or package dependencies are
introduced.

Directory Services owns numeric group identifier allocation.
Local group records and system name and numeric identifier
resolution must agree before group identity is accepted.

MacOsAuthorizedGroup defines the dedicated local rudra group
and its administrative identification marker.

Conflicting group identities, inconsistent identifiers and
unrecognized existing groups block installation. Existing
groups are not silently replaced or repurposed.

MacOsInstallationContext distinguishes the explicitly resolved
intended non-root user from the administrator performing
privileged installation. The intended identity is revalidated
before authorization.

MacOsAuthorizedGroupInstallStep establishes the dedicated group.

MacOsGroupMembershipInstallStep depends on the group installation
step and establishes authorization for the intended user.

Initial preflight permits absence of resources that registered
prerequisites will establish. Native mutation requires those
prerequisites to exist at execution time.

Both contributions use the existing portable HostInstaller
without changing its contracts or orchestration.

Ordinary uninstallation retains the shared group and existing
authorization. Revocation of data-access authorization remains
a separate administrator responsibility.

Native command tests use substituted process execution.
Installation contribution tests use synthetic Directory Services
operations and the actual portable installation orchestrator.

Production storage validation and native installer composition
are integrated in subsequent provisioning increments.

Privileged group creation and real multi-user acceptance remain
outstanding. Directory membership changes may require a renewed
login session before runtime filesystem access is established.

**Implemented and developer-verified:**
`35fa55e318ff2534dbf5a5d1d3f27ebd824dc3e9`.

The developer confirmed successful local verification and pushed
the accepted implementation.

#### 7E.2A.3 — Shared storage and SQLite provisioning

MacOsStorageValidation defines the shared native data directory,
runtime parent and SQLite filesystem resource requirements.

Production host storage validation resolves the recognized Rudra
authorization group independently of existing filesystem ownership.

Native installation and runtime storage validation consume the
same resource ownership, permission, type and ACL requirements.

Missing resources are distinguished from native inspection failures.
Existing incompatible resources are rejected without automatic repair.

SqliteDatabaseProvisioner belongs to the SQLite persistence package.
It establishes fresh schema-free WAL-mode databases without creating
Rudra application tables, applying migrations or creating workflow
history.

Existing SQLite databases are inspected through their persisted
file headers without opening SQLite connections.

MacOsSharedStorageProvisioner establishes individual shared resources
through explicit native filesystem operations.

New SQLite databases are prepared inside private administrator-owned
staging directories on the destination filesystem and published
without replacing existing resources.

Temporary staging links are removed after publication. A completed
database resource must have exactly one hard link.

MacOsSharedDirectoryInstallStep depends on establishment of the
authorized group.

MacOsSharedDatabaseInstallStep and MacOsRuntimeParentInstallStep
depend on establishment of the shared storage directory.

All contributions use the existing portable HostInstaller.

Initial preflight permits absence of resources that registered
prerequisites will establish. Native execution requires those
prerequisites to exist.

Ordinary uninstallation retains shared directories, SQLite database
contents and auxiliary recovery resources.

Native filesystem tests use isolated canonical temporary directories
and the current process identity. SQLite provisioning tests verify
schema-free initialization and preservation of existing database,
WAL and SHM contents.

Native mutation requires trusted administrator-controlled ancestors.
Existing unsafe ancestors are not automatically modified.

Production installer composition and machine-wide lease activation
remain pending until the native integration slice.

Real administrator and multi-user acceptance remain outstanding.

**Implemented and developer-verified:**
`8ee2117293da5561721b167604abb4d08fabef4c`.

The developer confirmed successful local verification and pushed
the accepted implementation.

#### 7E.2B — Per-user runtime directory provisioning

MacOsRuntimeValidation provides shared native security validation
for private user-owned runtime directories and host ownership locks.

The host ownership provider, native Unix transport and installation
contribution consume the same private directory requirements.

MacOsResourceLayout defines the retained ownership lock and native
socket filenames.

MacOsStorageValidation owns reusable administrator-controlled
ancestor inspection.

MacOsUserRuntimeInstallStep establishes the intended user's private
numeric UID runtime directory.

The contribution depends on the shared runtime parent and intended
user group membership installation responsibilities.

The administrator creates the new directory with private permissions.
Native identity is verified before ownership is transferred to the
explicitly resolved intended operating-system user.

Existing valid directories are reused. Existing incompatible
resources block installation without automatic repair.

Host ownership locks and socket endpoints remain owned by the
runtime capabilities that create them.

Private runtime removal requires administrator authorization and
exclusive machine-wide installation ownership.

An existing ownership lock must be validated and exclusively
acquired before removal. Existing sockets, unexpected directory
contents and active host ownership prevent removal.

Directory removal is non-recursive. Other users' runtime directories,
shared storage and retained persistence remain unchanged.

Native tests use isolated temporary directories and substituted
Directory Services identities. Integration coverage verifies that
the existing host ownership provider accepts the provisioned
runtime directory.

Production installer composition and machine-wide lease activation
remain pending until the native integration slice.

Real cross-user ownership transfer and administrator-level
acceptance remain outstanding.

**Implemented and developer-verified:**
`18a416b7c5ccc93bd479f148d2a958358682be99`.

The developer confirmed successful local verification and pushed
the accepted implementation.

#### 7E.2C — Production executable bundle installation

HostExecutableBundle describes an explicitly supplied existing
production executable bundle without performing native operations.

Native executable installation consumes compiled artifacts rather
than invoking development tooling or interpreting compiler output.

MacOsResourceLayout defines the machine-wide executable bundle
and installed production executable locations.

The executable bundle is established alongside, rather than inside,
the group-writable application data directory.

MacOsExecutableBundleProvisioner owns native source inspection,
private staging, content copying, metadata assignment, verification
and publication.

The complete relative source bundle layout is retained, including
the production executable, SQLite native library and supporting
assets.

Source artifacts and their controlling identities must be trusted
by the installation administrator. Unsafe links, resource types,
ownership, ACLs and permission combinations block installation.

Installed executable resources use administrator ownership,
the wheel group and normalized native permissions.

Bundle preparation occurs inside a private staging directory on
the destination filesystem.

Prepared file contents and security metadata are verified before
publication.

Publication occurs within an administrator-controlled parent
while trusted composition retains exclusive machine-wide
installation ownership.

Existing executable resources are not deliberately replaced.
Different installed contents require a separate explicit upgrade
operation.

Repeated installation verifies source and destination resource
layout, normalized permissions and byte-for-byte file equivalence.

Source-free verification establishes installed filesystem
structure and security metadata, not executable authenticity
or source content equivalence.

MacOsExecutableBundleInstallStep contributes the shared executable
installation responsibility through the existing HostInstaller.

Executable provisioning has no shared storage or individual user
authorization prerequisites.

Ordinary per-user uninstallation retains the machine-wide
executable bundle and shared application persistence.

Native tests use isolated temporary directories, synthetic
executable artifacts and the current process identity.

Tests verify complete layout preservation, normalized metadata,
idempotency, incompatible resource rejection, staging cleanup
and retained persistence.

Installation does not execute supplied bundle binaries under
administrator privileges.

Production installer composition, real executable relocation,
native library loading and administrator-level acceptance
remain outstanding.

**Implemented and developer-verified:**
`42b1ab51cda2e911dccd2c2b4785955f6b96bc43`.

The developer confirmed successful local verification and pushed
the accepted implementation.

#### 7E.2D — Native installer composition and integration

MacOsCoordinatedHostOwnershipProvider composes shared machine-wide
installation coordination with exclusive per-user host ownership.

Machine-wide shared ownership is acquired before per-user ownership.

The combined lease implements the existing HostOwnershipLease contract.

HostComposition retains its existing ownership and resource disposal
semantics without modification.

Unconfirmed application resource disposal retains both ownership
scopes until process termination.

Production host startup requires existing native coordination and
rejects root execution.

HostInstallation composes native exclusive mutation ownership with
the existing portable HostInstaller.

The application boundary retains exclusive ownership throughout
portable preflight, resource mutation and final verification.

Explicit first-use mutation may establish persistent coordination
before managed-resource preflight.

Read-only planning and verification do not create coordination
resources or mutate managed installation resources.

Native macOS composition registers all seven installation
contributions through one portable HostInstaller.

Local host installation composition selects native implementations
without exposing platform-specific provisioning responsibilities
to CLI consumers.

The production CLI exposes explicit host plan, install, verify
and uninstall operations.

The intended operating-system user is supplied explicitly.

Executable source bundles are supplied as absolute filesystem paths.
Installation does not invoke development tooling.

Native installation contention is classified through a host-level
exception contract and mapped to the temporary conflict exit status 75.

Ordinary per-user uninstallation retains machine-wide executable
resources, authorization, workflow persistence, SQLite recovery
resources and installation coordination.

Integration tests exercise complete native installation composition
using isolated filesystem resources, real SQLite provisioning,
native ownership and substituted Directory Services.

Coordinated lifecycle tests verify that host execution excludes
installation and that unconfirmed communication disposal retains
machine-wide and per-user ownership.

CLI tests verify explicit argument validation, read-only planning,
execution outcomes, final verification and contention classification.

No changes to the portable SDK installation engine are introduced.

Initial migration requires all hosts predating native coordination
to be stopped.

Managed service configuration remains deferred to Epic 7E.3.

**Local implementation verification:** Passed the repository quality gates,
including isolated native installation and coordinated ownership tests.

**Privileged native acceptance:** Passed on November 30, 2026.
See the closure evidence in 7E.2D.2.

#### 7E.2D.1 — Native acceptance flow runs

The development launcher registers `flow list` and
`flow run macos-host-installation`. The default run performs read-only
preflight and production planning against an existing compiled bundle.
`--allow-system-changes` opts in to the native acceptance run. Only
production installer mutations use cached administrator authorization.

The flow builds and records a production artifact, verifies native
provisioning and source-aware idempotency, and executes the relocated
foreground host as the intended user. It checks authenticated
readiness, the mapped SQLite dylib, ownership contention, graceful
shutdown, and guarded runtime removal and reinstallation.

Removal requires evidence that this run created the private runtime and
lock. The flow compares shared resource identities and persistence
contents before and after ordinary removal. Reports under
`build/flows/` record environmental blockers separately from product
failures and classify a skipped removal as incomplete acceptance.
Repeat runs can select the exact retained production artifact with
`--bundle`.

Isolated runner tests cover development registration, preview behavior,
stage order, subprocess deadlines and cleanup, resource preservation,
and report classification. The automated flow is the verification
procedure for real macOS installer acceptance.
[Native acceptance flows](../DEVELOPMENT.md#native-acceptance-flows)

#### 7E.2D.2 — Acceptance flow refinement and closure

**Privileged fresh installation acceptance:** Passed on November 30, 2026,
on macOS 27.0 (build 26A428) at commit
`d7f2bc1d788377ec8a440da46d9e2cfde478dd8e`. All ten stages passed.
The recorded execution provisioned the real native resources, verified
source equivalence and idempotency, ran the relocated executable and
confirmed loading of the installed SQLite dylib. The authenticated CLI
remained responsive after all three contention probes returned 75.
The foreground child shut down gracefully and released its endpoint and
locks. Guarded removal retained the shared resources and SQLite
persistence, then reinstallation and final verification passed.
The machine-specific report is retained locally as
`build/flows/macos-host-installation-pknfyl/report.json`.

The development runner now selects fresh installation or
existing-installation regression explicitly. Fresh acceptance still
requires all ten stages. Regression requires the original bundle and
an already satisfied installation, verifies idempotency and native
execution, and preserves the pre-existing runtime. Removal is outside its
contract. Explicit retention keeps exact compiled artifacts under a
trusted durable source directory, and reports record their paths and
SHA-256 fingerprints. [Native acceptance flows](../DEVELOPMENT.md#native-acceptance-flows)

**Privileged existing-installation regression:** Passed on November 30,
2026, on macOS 27.0 (build 26A428). All nine required stages passed using
the original accepted bundle. The run verified source equivalence,
idempotency, relocated execution, SQLite dylib loading, and authenticated
CLI communication. Both contention probes returned 75, and the owned
host shut down gracefully. Final verification confirmed preservation
of the existing private runtime and durable SQLite contents. Removal
was outside the regression scenario. The machine-specific report is
retained locally as `build/flows/macos-host-installation-c6t3Pl/report.json`.

**Real multi-user acceptance:** Outstanding.

#### Historical service management implementation

The 7E.3A through 7E.3B.3H records below describe the retired
standalone LaunchAgent implementation. The current design is in
[7E.4](#7e4--explicit-host-lifecycle-and-native-login-startup).

#### 7E.3A — Portable service management contracts

Managed host service management is an optional platform capability
registered through the existing HostPlatformPlugin and
HostPlatformRegistry contracts.

The SDK defines HostServiceManager and HostServiceStatus beneath
its host service feature.

Service management exposes explicit inspection, installation,
uninstallation, startup, shutdown, activation policy and automatic
login startup configuration.

Installation, activation policy, native registration, managed process
execution and automatic login startup configuration remain independently
observable conditions.

Unknown native observations are not represented as confirmed negative
conditions. Incompatible installed configuration is distinguished from
absent configuration.

Native process execution does not establish application readiness.
Authenticated application connectivity remains the responsibility of
the existing SDK communication infrastructure.

Native composition establishes the trusted managed identity and
supplies the concrete service manager. Consumers do not provide
native service labels, executable paths, operating-system identities
or service-manager configuration.

Concrete service plugins follow feature-first, platform-second
organization under packages/host/lib/src/plugins/service/.

The initial macOS implementation will use a per-user LaunchAgent
with the service identifier nl.ingeniousdev.rudra.host.

The managed service will execute the existing foreground host
runtime under native process supervision. No separate daemonization
mechanism is introduced.

Automatic login startup requires explicit configuration. Automatic
process restart remains disabled until explicitly supported.

Service management must not implicitly provision application
resources, modify workflow persistence or terminate independently
started foreground hosts.

The existing host runtime, installation orchestrator and platform
plugin registry remain unchanged.

**Implementation verification:** Pending local verification.

**Native service implementation:** Deferred to 7E.3B.

#### 7E.3B.1 — Darwin launchctl capability

The macOS platform package provides DarwinLaunchctl beneath its
native services feature.

Each capability instance targets one non-root operating-system
identity and one native service label within the graphical login
domain associated with that identity.

Native command execution uses the absolute /bin/launchctl executable
with explicitly supplied arguments. No shell intermediary or
additional native binding is introduced.

The capability exposes domain inspection, service inspection,
activation policy inspection, registration, unregistration,
activation, graceful termination requests, enabling and disabling.

Activation does not request forced replacement of an executing
process. Unregistration always targets the fully qualified service
rather than the surrounding graphical login domain.

Effective identity is revalidated before every native operation.
Service mutations require execution under the managed non-root
identity. Administrator execution may attempt read-only inspection.

Native process results retain their original exit statuses and
diagnostic output. An unsuccessful command result is not interpreted
as evidence of service absence.

The native capability does not own service configuration validation,
lifecycle orchestration or application readiness.

Construction and target resolution perform no native operations.

Isolated tests substitute subprocess execution and effective
identity resolution. They verify command construction, authorization
boundaries and failure preservation without modifying native services.

**Implementation verification:** Pending local verification.

**Native service configuration:** Deferred to 7E.3B.2.

**Concrete service management:** Deferred to 7E.3B.3.

#### 7E.3B.2A — Native home resolution and LaunchAgent configuration

The macOS platform package provides DarwinHomeDirectory beneath
its native identity feature.

Home directory resolution queries the operating-system identity
directory using the resolved native UID.

The returned account name, UID and primary GID must match the
previously established DarwinUserIdentity.

Configured home directory paths must be absolute and lexically
unambiguous. Environment variables and conventional home directory
locations are not used as authoritative identity information.

Filesystem existence, canonicalization, ownership and permission
validation remain the responsibility of the consuming capability.

The host service feature defines MacOsLaunchAgentConfiguration
beneath packages/host/lib/src/plugins/service/macos/.

The native service identifier is nl.ingeniousdev.rudra.host.

The managed property list executes the installed production
executable using host start --foreground.

Automatic login startup defaults to disabled and requires explicit
configuration. Automatic process restart remains disabled.

The configured native process creation mask is POSIX 0007,
represented as decimal integer 7 in the property list.

The configuration capability renders deterministic property list
content and recognizes its supported canonical representations.

Externally modified or unsupported configuration is considered
incompatible. Noncanonical but semantically equivalent property
lists are conservatively rejected.

Configuration construction, rendering and recognition perform no
native operations.

Isolated tests verify native identity resolution, account consistency,
configuration policy and incompatible content recognition.

Native property list syntax is verified against disposable files
using plutil on macOS.

No native service configuration is installed or activated.

**Implementation verification:** Pending local verification.

**Configuration filesystem management:** Deferred to 7E.3B.2B.

**Concrete service management:** Deferred to 7E.3B.3.

#### 7E.3B.2B — LaunchAgent configuration filesystem management

The macOS host service feature provides
MacOsLaunchAgentConfigurationStore.

The store resolves the managed native account's configured home
directory and manages only
Library/LaunchAgents/nl.ingeniousdev.rudra.host.plist
beneath that home.

Configuration inspection and mutation require execution under
the intended non-root operating-system identity.

Administrator execution is not permitted to read configuration
content or modify user-controlled service resources through
this capability.

Native directory boundaries must be canonical, controlled by
trusted identities and protected against non-owner POSIX write
access. The managed home, Library and LaunchAgents directories
must belong to the intended user.

The home and Library directories may retain the recognized
standard macOS deletion-protection ACL. Unrecognized extended
ACLs are rejected. Existing directory permissions and ACLs
are never rewritten.

Missing LaunchAgents directories are established explicitly.
The store does not create missing home or Library directories.

Managed property lists require POSIX 0600 permissions, one hard
link, the intended user owner, no extended ACL and recognized
canonical configuration content.

Configuration inspection distinguishes confirmed absence from
incompatible resources and native inspection failures.

Installation preserves existing recognized configuration,
including explicitly configured automatic startup policy.

Configuration content is prepared privately on the destination
filesystem and verified before publication.

Initial publication does not deliberately replace an existing
resource. Explicit startup policy updates replace only recognized
and revalidated configuration.

Uninstallation removes only the recognized managed configuration.
Containing directories and unrelated entries are retained.

The store does not manage native registration, activation policy,
process execution or application readiness.

The consuming service manager must establish lifecycle
prerequisites and serialize cooperating service operations
across processes.

Path-based resource validation does not establish protection
against deliberate concurrent modification by the managed user.

Native filesystem tests use disposable configuration resources
and substituted home directory resolution. No test registers
or activates a native service.

**Implementation verification:** Pending local verification.

**Concrete service management:** Deferred to 7E.3B.3.

#### 7E.3B.2C — LaunchAgent configuration responsibility separation

The LaunchAgent configuration store retains its existing public
constructor and configuration operations.

Native directory validation, configuration inspection and
configuration mutation are separated into independently
constructible collaborators.

MacOsLaunchAgentDirectoryValidation owns the managed native
identity, home directory resolution, filesystem boundary
validation and protective ACL policy.

MacOsLaunchAgentConfigurationInspector owns read-only
configuration observations, native file metadata validation,
canonical content recognition and resource consistency comparisons.

MacOsLaunchAgentConfigurationWriter owns explicit directory
creation, private configuration preparation, guarded publication,
configuration replacement and removal.

The writer consumes the inspector for validation and subsequent
verification rather than duplicating filesystem security checks.

The store constructs its collaborators using one shared native
identity and directory validation capability.

Configuration operations remain independent of native service
registration, activation policy and process execution.

The public configuration observation and conflict exception
remain available through the existing configuration store import.

The internal configuration snapshot retains the native identities
required for resource consistency validation.

Directory absence is revalidated immediately before directory
creation. Configuration observations are revalidated before
preparing private staging resources and again before publication.

Existing ownership, permission, ACL and canonical content
requirements remain in force.

The existing configuration store tests remain unchanged.
Independent directory validation, inspector and writer tests
exercise the extracted responsibilities.

Failure-path tests verify that stale observations prevent mutation
and that unsuccessful publication preserves independently
established configuration while removing private staging resources.

No additional dependencies, native bindings, SDK contracts or
service lifecycle operations are introduced.

Cross-process service operation serialization remains the
responsibility of the consuming service manager.

**Implementation verification:** Pending local verification.

**Concrete service management:** Deferred to 7E.3B.3.

#### 7E.3B.3A — Typed service lifecycle execution

The host service feature provides ServiceOperationStep and
ServiceOperationRunner beneath its lifecycle infrastructure.

Each lifecycle step encapsulates an independently executable
responsibility and consumes an operation-specific typed context.

Steps return the resulting context, including newly established
operation evidence. Immutable context semantics are preferred
over mutation of previously supplied observations.

The runner captures the complete declared step sequence before
execution and executes its responsibilities sequentially.

Each step receives the context returned by its predecessor.
An empty sequence returns the original context unchanged.

Execution failures propagate without translation and prevent
subsequent steps from executing.

The runner does not implicitly retry failed operations, roll
back native changes or dispose of operation-owned resources.

Native operations may partially succeed. Subsequent execution
must establish actual resource conditions rather than assume
transactional rollback.

Execution sequencing is independent of native ownership and
resource lifetime management.

Ownership and mandatory resource disposal must encompass the
complete operation, including unsuccessful execution.

The runner retains no operation context between invocations
and does not implicitly serialize independent executions.

Lifecycle execution infrastructure contains no platform-specific
dependencies and remains local to the host service feature.

Concrete lifecycle steps will be composed by the platform-specific
service manager rather than implemented as private manager methods.

Independent tests verify ordered execution, context propagation,
asynchronous sequencing, stable operation definitions and
failure propagation.

No native service operations, additional dependencies, SDK
contracts or production composition changes are introduced.

**Implementation verification:** Pending local verification.

#### 7E.3B.3B — Native service observation and interpretation

Native service observation separates configuration installation,
native registration, activation policy and managed process execution.

MacOsLaunchctlInterpreter recognizes explicitly supported native
diagnostic representations. Native diagnostic output is not a stable
programmatic API.

Successful command execution alone does not establish managed
registration identity or managed process execution.

Service absence requires a recognized service-not-found diagnostic
for the intended native identity and service label within a previously
confirmed graphical login domain.

Arbitrary native failures and unavailable graphical domains remain
unknown rather than establishing absence or inactivity.

Managed execution requires consistent running state, active count
and positive native process identifier evidence.

Managed inactivity requires recognized inactive state and compatible
process identifier evidence, or confirmed registration absence.

Native registration matching considers the expected configuration
pathname, service type, executable, arguments and supported
activation properties.

Incompatible and unrecognized registrations must not authorize
service mutation.

Native activation policy interpretation recognizes supported
descriptive and historical boolean override representations.
An absent override establishes default enablement only when the
complete supported representation and canonical default are known.

MacOsServiceObserver combines independent configuration and native
observations without treating them as an atomic operating-system
snapshot.

MacOsServiceCommands performs explicit native mutations and preserves
original unsuccessful native results through MacOsLaunchctlFailure.

Native launchctl subprocess execution has an explicit deadline.
A timeout terminates the launchctl subprocess, not the managed
service process, and propagates a potentially partial native failure.
Native subprocess disposal must complete before ownership is released.

The supported diagnostic representations require native acceptance
verification on the supported macOS versions.

**Implementation verification:** Pending local verification.

#### 7E.3B.3C — Cross-process service operation ownership

ServiceOperationLifetime retains ordered ownership scopes around
complete service operations.

Ownership acquisition precedes initial native observation.
Ownership disposal follows final verification and also occurs
after unsuccessful acquisition or operation execution.

Previously acquired resources are disposed of in reverse order.
Simultaneous operation and disposal failures retain both original
failure objects and stack traces.

Native service operation ownership uses a persistent exclusive
Darwin lock located at:

`<resolved-home>/Library/.rudra-service.lock`

The user Library boundary and lock metadata are validated using
the existing native configuration and runtime security capabilities.

The service operation lock is independent of the runtime directory
and host execution ownership lock.

The persistent lock entry is retained following ownership disposal.
Cooperating processes must not unlink or replace the coordination
resource.

Production service mutations acquire ownership in the following
order:

1. Shared machine-wide installation coordination.
2. Exclusive per-user service operation ownership.
3. Temporary host execution ownership probing when required.

The temporary host ownership probe releases any acquired descriptor
before native registration or activation.

The service manager never retains exclusive host execution ownership
while requesting managed process startup or shutdown.

The managed host continues acquiring shared machine-wide coordination
followed by exclusive per-user host execution ownership.

Administrator installation retains exclusive machine-wide coordination
and is therefore excluded while a service mutation is executing.

Service inspection remains read-only and does not acquire mutation
ownership.

Service mutation requires previously provisioned machine-wide
installation coordination. No application provisioning or privilege
escalation is performed implicitly.

The native service lock remains outside the private runtime directory
so its persistent presence does not invalidate existing runtime
uninstallation requirements.

A temporary host ownership observation cannot prevent an independent
foreground host from acquiring ownership after the observation.
The existing host ownership provider remains authoritative for
exclusive application execution.

Cross-process tests exercise actual Darwin ownership, contention,
process termination, independent host admission and reacquisition.

**Implementation verification:** Pending local verification.

#### 7E.3B.3D — Managed startup and shutdown pipelines

Managed startup uses immutable operation-specific evidence and an
explicitly ordered lifecycle:

- Native startup prerequisite validation and registration.
- Explicit activation when required.
- Bounded managed execution verification.

Startup requires compatible installed configuration, known native
activation permission and recognizable native registration and
execution conditions.

When activation is necessary, the installed production executable
bundle is validated and competing exclusive host execution ownership
is inspected.

Native registration may initiate execution through RunAtLoad.
A successful bootstrap of an automatic-start definition is followed
by execution verification rather than an additional kickstart.

Existing inactive registrations may receive an explicit kickstart.
Native activation never requests forced replacement.

Failed or unconfirmed activation is not retried automatically.

Managed shutdown uses an independent immutable operation context
and an explicitly ordered lifecycle:

- Graceful native SIGTERM request when execution is confirmed.
- Bounded managed termination verification.

Shutdown targets only a recognizable managed native registration.
An unregistered or inactive service requires no termination request.

Shutdown preserves installed configuration, native registration
and activation policy.

Independently started foreground hosts must remain unaffected.

Failed graceful termination is not followed by forced termination,
implicit unregistration or another mutation attempt.

Lifecycle verification performs bounded read-only observations.
Native process execution does not establish authenticated application
readiness.

**Implementation verification:** Pending local verification.

#### 7E.3B.3E — Configuration and activation policy operations

Configuration installation, configuration removal, native activation
policy and automatic login startup have separate typed lifecycles.

Installation establishes canonical configuration without requesting
native registration, activation or automatic login startup.

Existing compatible configuration and explicitly configured native
activation policies are preserved.

A new configuration requires confirmed native registration absence.

Uninstallation requires confirmed managed inactivity. A recognized
inactive native registration may be retired before configuration
removal.

Uninstallation never implicitly terminates an executing service.

Native enablement and disablement require compatible installed
configuration and recognizable activation policy observations.

An actual activation policy change additionally requires a safe
native registration condition.

Enablement and disablement do not implicitly start or terminate
managed execution.

Automatic login startup modification requires compatible installed
configuration.

An already satisfied login startup policy requires no native
registration or configuration mutation.

An actual login startup configuration change requires confirmed
managed inactivity.

A recognized inactive native registration is retired before replacing
its configuration so launchd cannot retain a stale loaded definition.

Automatic login startup modification does not implicitly terminate,
activate, enable or disable the managed service.

Every operation confirms its explicitly requested outcome.

Native failures preserve partial changes. No implicit rollback or
repeated mutating operation is introduced.

**Implementation verification:** Pending local verification.

#### 7E.3B.3F — Native service manager composition and plugin registration

MacOsHostServiceManager implements the complete portable
HostServiceManager contract.

Public orchestration methods define independently typed lifecycle
step sequences.

ServiceOperationRunner executes lifecycle responsibilities.
ServiceOperationLifetime establishes and disposes native ownership.

Native observation, diagnostic interpretation, mutation, startup
prerequisites, inactive registration retirement and bounded lifecycle
verification remain independently composed responsibilities.

Operation contexts retain immutable observations, explicit requested
policy values and actual native command results.

Universal mutable lifecycle contexts and completion flags are not
introduced.

MacOsHostServicePlugin composes the inactive native service manager
for a trusted non-root operating-system identity.

The plugin registers HostServiceManager through the existing
HostPlatformRegistration contract.

Construction and registration perform no native operations or
resource acquisition.

The native plugin is exposed through the host package for subsequent
trusted product composition.

Portable SDK contracts, existing lifecycle runner infrastructure,
host execution, communication and persistence remain unchanged.

Synthetic native command tests and disposable native configuration
filesystem tests exercise the complete service manager without
registering or activating actual operating-system services.

The existing macOS diagnostic interpretation and the complete native
managed service lifecycle require explicit acceptance verification.

**Implementation verification:** Pending local verification.

**Service installation contribution and product composition:**
Deferred to 7E.3C.

**CLI service lifecycle integration:** Deferred to 7E.3D.

**Explicit executable bundle replacement:** Deferred to 7E.3E.

**Native service acceptance flow and Epic 7 closure:** Deferred to 7E.3F.

#### 7E.3B.3G — Native service readability and documentation review

The native service implementation introduced in 7E.3B.3 receives
a focused readability and documentation review before subsequent
product composition.

Independently constructible service responsibilities provide
meaningful DartDoc usage examples.

Native ownership acquisition separates resource acquisition,
ownership transfer, post-acquisition validation and resource
identity consistency comparisons.

Ownership diagnostics distinguish missing resources, directory
replacement and lock replacement.

Pathname identity comparison is explicitly distinguished from
descriptor-level filesystem identity verification.

Temporary host execution ownership probing documents its native
acquisition semantics, contention interpretation, resource
consistency checks and mandatory descriptor disposal.

Native diagnostic interpretation separates diagnostic boundary
recognition, field extraction, process execution interpretation,
registration identity, executable arguments and activation
property comparison.

Unsupported or contradictory native evidence retains the existing
conservative interpretation behavior.

Portable service observations distinguish incompatible
registration evidence from insufficient native diagnostic evidence.

Bounded lifecycle verification separates observation acceptance,
resource compatibility, observation limits and failure reporting.

Service operation lifetime documents recursive ownership
acquisition, reverse-order disposal and preservation of
simultaneous operation and disposal failures.

Lifecycle steps document the reasons for native prerequisites,
idempotent execution, reobservation and separation of command
results from verified native conditions.

Operation contexts explicitly distinguish previous native
observations from subsequent successful command results.

Service manager orchestration and platform composition retain
their existing architectural responsibilities.

No new public contracts, native capabilities, dependencies or
service lifecycle functionality are introduced.

Existing tests remain unchanged.

**Implementation verification:** Pending local verification.

**Native diagnostic and service acceptance verification:**
Deferred to 7E.3F.

#### 7E.3B.3H — Native service correctness hardening

The service operation lock, host execution probe, exclusive host lock and
installation coordination lock now validate the entry held by a successfully
opened descriptor. Before this change, pathname checks could agree before and
after open even when the descriptor referred to a different inode. The host
ownership provider returned its descriptor after pre-acquisition checks alone.

The macOS platform package calls `fstatx_np(int, struct stat *, filesec_t)`
with Darwin's 64-bit inode layout and queries the resulting `FILESEC_ACL`
property. The binding uses the existing stat snapshot and file-security
helpers. The development Mac exercised the arm64 export. The SDK also lists
the suffixed 64-bit inode export for x86_64.

Successful acquisition now requires an acceptable descriptor and pathname
observation with matching device and inode. A previously observed entry must
retain its identity. The same lock policy applies to both observations,
including the required owner UID, file type, permissions, a single hard link and
absence of an extended ACL. The containing directories retain their
capability-specific validation and are reobserved after open. Explicit runtime
uninstallation also checks its held descriptor before removing an inactive
lock. Existing entries are left as found during acquisition. On installation
coordination first use, exclusive creation is followed by validation of the
restrictive initial mode, descriptor-based `fchmod` and validation of the
final mode.

Shared host ownership rollback releases an acquired lease once after a failed
acquisition or validation. If release succeeds, the original error and stack
propagate. A simultaneous release failure retains both errors and stacks.
Nested failures preserve additional disposal evidence. The service lifetime
uses the same mechanism while retaining its exception type and reverse release
order. Coordinated host shutdown releases the per-user lease first. If per-user
disposal fails, the machine lease remains retained.

Registration interpretation now checks tab-indented service and nested block
boundaries, unique fields, GUI session agreement, executable and printed
argument order, activation properties, the explicit octal umask, and the
visible environment. Observed deviations in launch scheduling, Mach or socket
activation, standard I/O paths, working directory and other visible launch
settings are incompatible. Missing, malformed, contradictory or unsupported
evidence leaves compatibility unknown. Canonical disk configuration,
native registration compatibility, process execution and authenticated
application readiness remain independent observations.

**Native evidence.** Disposable LaunchAgents were loaded into the current
user's graphical domain on macOS 27.0 build 26A428 (arm64). The fixtures used
unique labels and temporary paths and were removed and checked for absence.
The host application's production service was untouched. The fixtures showed
manual and automatic startup, the runtime diagnostics after termination, an
omitted unset umask, and a configured decimal mask of 63 printed as octal
`77`. They showed separate job, default and inherited environment blocks,
`runatload` and `keepalive` properties, interval and event triggers (including
conditional KeepAlive), filesystem mount startup, Mach endpoints and sockets.
The launchctl bootstrap required running outside the development sandbox
under the same user identity.

**Limits and test coverage.** Device and inode comparisons and pathname
security checks are point-in-time observations. They neither lock the
containing directory nor prevent pathname changes after validation. The
temporary host probe still cannot reserve future execution. Native tests
demonstrate descriptor identity, ACL and hard-link inspection, descriptor-only
permission changes, replacement between matching pathname observations, and
lock release on validation failure. Deterministic rollback tests inject
acquisition, validation and disposal failures, including nested failures.
They exercise the failure handling without inducing a kernel close error.

The launchctl manual describes `print` output as a diagnostic format that can
change across releases. Two native fixtures with different argument vectors
produced identical printed arguments because embedded newlines were emitted
verbatim. Compatibility therefore covers recognized visible evidence against
the canonical configuration. Complete loaded-definition attestation would need
a different source of evidence. Parser tests exercise normalized captures
and malformed or incompatible variants. Intel, other macOS releases and
end-to-end production service behavior remain unverified in this slice.

**Implementation verification.** The focused host and Darwin suites passed,
including the 41 registration compatibility cases. Dart formatting, static
analysis, `./rudra verify all` and `git diff --check` passed. Workspace
verification ran eight package suites with 2,037 passing tests and two
skipped tests. The workspace root was skipped because it has no test
directory. The full run used the current user outside the sandbox, where
macOS resolves the existing protective ACL fixtures to `group:everyone`.

##### Native registration compatibility policy review (historical)

The simplified policy below supersedes this review's compatibility rules.
The native observations and verification results remain relevant evidence.

| Responsibility | Compatibility rule |
| --- | --- |
| Native service identity | Retain checks for the exact graphical service target, configuration pathname, LaunchAgent type and GUI UID. The domain's printed audit session ID must agree with the separate `asid` field. |
| Canonical Rudra configuration | Retain the expected executable, inferred program, exact printed argument lines, explicit octal umask `007`, and the selected RunAtLoad policy. KeepAlive remains incompatible. The previously documented argument-boundary ambiguity still applies. |
| Explicit execution and activation differences | Keep rejecting interval activation, event triggers and channels, Mach endpoints, sockets, a working directory, redirected standard I/O and an explicit `nice` setting. A populated `resource limits` block now establishes incompatibility. The observed properties for mounts, low-priority I/O, debugger waits, transactions, pressured exit and launch-once execution also establish incompatibility. Empty override blocks remain unknown. |
| Effective process profile | The observed `daemon (3)` profile is compatible. Background, Interactive and Adaptive were distinguished by disposable fixtures and are incompatible. An unfamiliar printed profile is unknown. The field remains optional. |
| Effective settings with uncertain provenance | Keep the supported values for minimum runtime, exit timeout, proxy startup suspension, Jetsam category and thread limit, CPU monitor and sanitizer flags when printed. A different value leaves compatibility unknown and still blocks lifecycle mutations. |
| Operating-system memory policy | Jetsam priority and active and inactive memory limits are recognized system policy fields. Their literal values no longer determine compatibility. The separately observed explicit `resource limits` block and pressured-exit properties still block managed operations. |
| Job environment | Require a structured job environment and the intended `XPC_SERVICE_NAME`. An observed launchd-injected decimal `OSLogRateLimit` is optional and its value can vary. Extra job keys, including a job-level override of an ambient variable, are incompatible. Duplicate keys remain ambiguous. |
| Default and graphical domain inherited environment | Recognize these separately from the job environment. Both scopes are optional. Values for `PATH`, `SSH_AUTH_SOCK`, `LANG` and the supported `LC_*` locale fields can vary. Unreviewed ambient keys and malformed maps leave compatibility unknown. The managed executable and native lifecycle commands use absolute paths. |
| Runtime process and resource observations | Keep checking consistency of the top-level state, active count and PID. Transitional evidence can establish compatibility while execution remains unknown. Run, fork, exec, initialization, trampoline and allocation observations, exit detail, immediate reason and recognized coalition records are runtime data. The `started suspended` field is now treated as start history. The explicit debugger property is a separate check. |
| Unsupported or ambiguous evidence | Keep rejecting positive interpretation of unsupported top-level names, wrong field shapes, duplicate or unrecognized properties, malformed blocks and missing or contradictory safety-relevant observations. Startup and graceful shutdown both require the same compatibility evidence. |

**Native evidence.** Disposable agents on macOS 27.0 build 26A428 (arm64)
exercised manual bootstrap and kickstart, automatic activation on bootstrap,
process readiness, SIGTERM handling with exit status zero, retained inactive
registration, bootout and confirmed absence. An executable in a temporary
directory verified the canonical argument shape and recorded signal handling.
The fixture's self-applied niceness and file-limit changes did not change its
printed registration. By contrast, job-level Nice and SoftResourceLimits
appeared as separate diagnostic entries. Explicit debugger startup retained
`started suspended = 1` after the process continued and still showed
`wait for debugger` in the properties. The production service and graphical
domain environment were left alone.

The local `launchd.plist(5)` describes `ExitTimeOut` as system-defined.
Apple's published launchd source manual documents 20 seconds. The
unconfigured fixture on this Mac printed five seconds.
Fixtures confirmed that explicit `ExitTimeOut` and `ThrottleInterval` use the
same fields as their defaults. Explicit values matching those defaults and
explicit `ProcessType=Standard` produced the same diagnostic as omission.
The effective-value comparison can therefore still block an otherwise
canonical registration on a system with unfamiliar values. Automatically
allowing such values would also allow explicit changes to exit and restart
timing. The current policy keeps them unknown until supported evidence can
distinguish them. Apple describes Jetsam priority and active and inactive
budgets as values supplied by the system's memory policy database. Their
printed values cannot independently establish provenance or rule out an
undisclosed configuration source. [LaunchAgent configuration reference](https://github.com/apple-oss-distributions/launchd/blob/main/man/launchd.plist.5)
· [Apple XNU memory policy documentation](https://github.com/apple-oss-distributions/xnu/blob/main/doc/vm/memorystatus.md#jetsam-bands)

An explicit job `PATH` or `SSH_AUTH_SOCK` appeared in the job block even when
it matched the default or inherited value. Explicit `OSLogRateLimit` produced
duplicate entries whether its value matched the injected value or differed.
An explicit `XPC_SERVICE_NAME` equal to the label printed identically to the
injected service name. The diagnostic confirms the visible service name and
cannot attest the origin of that matching value.

**Replay and acceptance.** Captured manual and automatic diagnostics passed
the existing policy without modification. Replaying the running captures
with changed ambient and Jetsam observations reproduced the old policy's
failure at the graceful shutdown prerequisite. The revised policy accepted
both replays. Synthetic lifecycle tests exercise activation verification and
graceful shutdown with those changes, including changes introduced after
successful startup. They also verify that explicit and ambiguous safety
differences still prevent SIGTERM.

Native acceptance in 7E.3F must repeat the complete lifecycle on supported
macOS versions and hardware, including Intel, and in different graphical
user environments. In particular, verify effective execution defaults,
spawn profiles, resource and runtime field shapes, and the separation and
injected keys of job, default and inherited environment scopes. Variants
replayed from the current host are policy tests. They do not establish which
specific alternate values another release or machine will print.

**Policy verification.** The 149 focused interpreter and service lifecycle
tests passed, along with Dart formatting, static analysis,
`./rudra verify all` and `git diff --check`. The workspace run completed
eight package suites with 2,063 tests passed and two skipped.

##### Simplified native registration compatibility policy

Rudra manages cooperating processes under a trusted operating-system
identity. A launchctl diagnostic supplies evidence for the managed lifecycle
operation. Canonical configuration, executable bundle and native ownership
validation remain the strict checks on resources Rudra owns.

The interpreter checks the targeted GUI registration, its configuration
pathname, LaunchAgent type, executable, printed arguments and GUI session.
Native process observations must have consistent state, active count and PID.
The canonical policy requires matching RunAtLoad, no KeepAlive and an
explicit octal umask of `007`. Recognizable additional activation or restart
mechanisms and explicit job overrides remain incompatible. These include the
observed timer, event, socket and Mach activation forms, lifecycle flags,
job environment overrides, working directory and standard I/O paths.
Authenticated application readiness is verified independently.

Malformed, missing, duplicate or contradictory evidence remains unknown
where it affects these checks. Block structure keeps nested observations
from supplying top-level evidence. A structurally valid new field, including
a new field inside runtime output, carries no compatibility requirement.
Unrelated property flags are ignored. Recognizable lifecycle flags still
require an unambiguous representation.

Compatibility no longer compares native timing, process profiles, Jetsam or
CPU resource policy, sanitizer settings, coalition fields, incidental
runtime details, system-injected logging or graphical domain environment
values. The job environment must still provide the expected
`XPC_SERVICE_NAME` and is checked for noncanonical entries. Both injected and
explicit logging entries are ignored. Resource tuning visible through
`nice`, `resource limits` or the low-priority I/O flag is also outside this
comparison.

The reduced policy can accept an explicit override when its only evidence is
an incidental setting or an unrecognized flag. It relies on cooperation
under the managed identity and authorizes operations from the visible native
evidence. Argument boundaries and the full loaded definition cannot be
reconstructed from launchctl output. Native acceptance in 7E.3F must exercise
the lifecycle and verify the required diagnostic evidence on supported
macOS versions, hardware and graphical user environments.

Replay of the existing native captures accepted the manual and automatic
lifecycle observations. It also accepted the captured timeout, throttle,
process profile, niceness and resource-limit overrides. Captured job
environment overrides, interval activation and debugger waits remained
incompatible. The service lifecycle regressions verify that new incidental
fields, resource settings and inherited values preserve graceful shutdown.

**Verification.** Formatting, static analysis, 149 focused tests,
`./rudra verify all` and `git diff --check` passed. The workspace run
completed eight package suites with 2,063 tests passed and two skipped.
The three production interpretation files went from 999 to 799 source
lines, including comments and whitespace.

#### 7E.4 — Explicit host lifecycle and native login startup

The host application owns the startup and shutdown pipelines. The
`HostServiceManager` platform capability exposes start, stop and explicit
login configuration.
The existing installer continues to own installation resources and requires
exclusive machine-wide ownership for removal. A per-user operation lease
serializes lifecycle requests. The existing per-user execution lease remains
authoritative for execution and prevents concurrent foreground, manual and
login hosts from binding endpoints or opening persistence.

- `host install` checks and provisions the signed GUI-less `Rudra.app`,
  the existing shared SQLite layout and private runtime resources.
- `host start` accepts an existing host after an authenticated state read.
  Otherwise it checks installation, offers provisioning if required, and
  offers login registration when Service Management finds no registration.
  It launches the installed executable as a detached process if needed and
  waits for an authenticated state response. An unavailable or unresponsive
  owner does not authorize a competing launch.
- `host stop` identifies the managed process over the existing authenticated
  application session, requests normal shutdown on that same session and
  waits for Darwin's process-exit event. The lifecycle also checks that
  ownership was released. Foreground execution declines managed shutdown.
- `host login enable` checks for compatible installed resources and applies the
  same registration path used during startup. Repeated enable preserves an
  existing registration and reports when System Settings approval is required.
- `host login disable` confirms the absence of the bundled registration.
  When unregistration is required, it reserves the per-user execution lock.
  If a host is active, it asks the user to stop the host and retry.
- `host uninstall --user <username>` retires the intended user's login
  registration, private runtime and service lock. It preserves the app,
  other users' installations, shared history and authorizations. Group
  membership allows authorized users to recover their history after
  reinstalling.
- `host uninstall --all` retires native login registrations, runtime and
  coordination resources, and the signed app including its libraries and
  bundled agent. The database, WAL and SHM files, storage permissions,
  dedicated group and root-owned confirmation of native unregistration
  remain wherever workflow history is retained. The final inventory
  reports their presence and purpose.
- `host uninstall --all --purge` requires confirmation, then removes all
  verified Rudra-owned resources, including historical workflow data and
  the authorization group. `host plan --uninstall` accepts the same scope
  flags and performs read-only inspection.
- Explorer offers explicit startup only after native transport reports that
  the default local listener is absent. Acceptance dispatches the same
  application operation as `host start` and ends the Explorer invocation.
  SDK connections remain passive.

The `Rudra.app/Contents/Library/LaunchAgents` definition uses
`BundleProgram` and `RunAtLoad`, with no restart or demand-activation
keys. Generated Dart Objective-C bindings call
`SMAppService.agent(plistName:)`, `status`, `register()` and
`unregister()` from the installed executable. Registration can launch
immediately. Unregistration can terminate a running agent, so the
installer first excludes running Rudra hosts. The package keeps the
Dart build's SQLite dylib beside the Objective-C runtime library.

A legacy per-user plist at
`~/Library/LaunchAgents/nl.ingeniousdev.rudra.host.plist` blocks native
login migration and complete uninstall. It does not prevent explicit
manual startup. The new bundle uses a distinct label. The presence of a
legacy file does not establish which definition a loaded label belongs
to, and its absence does not prove a legacy job was unloaded.

**Disposable native observations on macOS 27.0 (26A428)**

| Condition | Public Service Management status and runtime evidence |
| --- | --- |
| Fresh valid signed app | `notFound`. Unconditional unregister returned an error. |
| Register | `enabled`. The agent started immediately. |
| Process terminated externally | `enabled`. The agent did not restart. |
| Manual unload, bootout or activation override changes | `enabled` persisted across unload, bootout, disable and enable. The endpoint must be examined independently. |
| Bundled plist missing or modified, signature invalid | `notFound`. Rudra's bundle validation also rejects the installation. |
| App moved away from its installed path | The executable at that path is absent. Launching the moved probe still reported `enabled` under its bundle identity. |
| System Settings switched off and back on | `requiresApproval` after switching off and `enabled` after switching on. macOS terminated and then started the probe. |
| External unregistration | `notRegistered`. Unregistering the running probe delivered SIGTERM. |

`enabled` establishes registration and eligibility as reported by
Service Management. It cannot establish that the job is loaded, running
or reachable, or describe a launchctl activation override. `notFound`
can also reflect an unavailable or damaged bundle. Rudra validates the
installed package independently and requires native success when
unregistering a recognized registration. A missing or damaged installed
app prevents confirming unregistration. SDK connection establishment
does not activate launchd. No launchctl inventory, diagnostic parsing or
private registration data is used.

The baseline disposable product scenario exercised a standalone Dart
development launcher and a production AOT app, with isolated storage,
a private socket and a unique login label. Those observations predate the
final login command implementation.

##### Removal safety and acceptance

Removal uses the portable installer and the macOS contributions. Before
any mutation it checks resource ownership and expected entries and holds
exclusive machine ownership so Rudra hosts cannot start. A previously
provisioned account can remain in the native membership inventory after
its runtime has disappeared. Rudra also checks local service lock and
legacy paths. A missing graphical session, unverifiable bundle or
recognized legacy definition blocks removal until the administrator
resolves the reported issue.

The installer records successful login confirmation before retiring the
bundle and deleting its validated entries. It reports separately which
changes completed and where execution stopped. A retry can continue
after app retirement because the confirmation describes the enrolled
users and the retired bundle's identity. Final verification precedes
unlinking the machine lock. Existing descriptors must match the current
pathname to authorize an operation, and no removal work follows that
unlink. macOS may keep historical Login Items records under its own
maintenance policy. [Apple Service Management installer guidance](https://developer.apple.com/documentation/ServiceManagement/updating-your-app-package-installer-to-use-the-new-service-management-api)

The [disposable machine-removal scenario](../DEVELOPMENT.md#disposable-machine-removal-acceptance)
covers declined confirmation, retained SQLite bytes, full purge,
repeated removal, fresh installation and a final native inventory.
Feature tests cover unavailable sessions, missing or damaged packages,
an abandoned endpoint, contention, unexpected files and partial failure.

##### Disposition of 7E.3C through 7E.3F

| Responsibility | Final disposition |
| --- | --- |
| **7E.3C** Service installation contribution and product composition | Complete under the simplified lifecycle. The signed executable bundle contribution provisions the bundled LaunchAgent. The former standalone plist installation and activation policy contributions were superseded. The macOS composition owns identity, bundle discovery, signature validation, administrator provisioning, and private entrypoint dispatch. The generic composition selects the platform. Per-user uninstall retires the bundled registration under exclusive installer ownership. |
| **7E.3D** CLI service lifecycle integration | Implemented. `host start`, `host stop`, and `host login enable\|disable` delegate to the host capability. The SDK stays passive and Explorer delegates confirmed local absence to explicit startup. Activation override management and service inventory commands were superseded. |
| **7E.3E** Explicit executable bundle replacement | Deferred as release management. Source-free verification validates installed layout, security metadata, and signature. With a source it also compares contents. Staged publication handles an absent destination and refuses to replace an existing bundle, including a different valid build. Per-user uninstall retains the shared app. A future upgrade operation needs explicit administrator authorization, machine-wide inactivity, verified staged replacement and recovery, and a check of login behavior across the update. An initial managed installation and its removal/reinstallation of per-user resources can be accepted independently of upgrade. |
| **7E.3F** Native acceptance and Epic 7 closure | The existing acceptance flow now checks absence of login registration after installation, foreground protection, and explicit managed and login operations in the fresh scenario. Privileged and cross-user production runs, actual logins, and OS-driven policy cases remain open. The former launchctl diagnostic compatibility matrix was superseded by public Service Management status and independent authenticated runtime checks. |

Process-control messaging now lives in shared host lifecycle code.
Darwin process observation, process creation and Service Management
remain in macOS features. The SDK dependency graph excludes Objective-C,
and the host's Objective-C build hook skips non-Apple targets before
discovering Apple tools.

##### Finalization change inventory

- Added the CLI's `host_login_command.dart` and its command tests.
  Added `composition/macos/macos_host_service.dart` in the host.
- Moved `managed_host_messaging.dart` from `lifecycle/macos/` to
  `lifecycle/`. This removes the old path without changing the message
  names or wire format.
- Updated `product_cli_composition.dart` and `host_cli_module.dart` in
  the CLI, and `host_service_manager.dart` in the SDK. The public
  contract adds `set_login_enabled(enabled: ..., report: ...)`.
- Updated `local_host_service.dart`, `macos_host_composition.dart`,
  `macos_managed_host.dart`, `macos_login_integration.dart`,
  `macos_host_service_manager.dart`, `macos_host_service_plugin.dart`,
  and the host package manifest.
- Updated `macos_host_installation_flow.dart`,
  `macos_host_installation_flow_test.dart` and
  `macos_host_service_manager_test.dart`. Updated ADR 0008,
  this record, and the development guide.

The change adds a net 251 production Dart lines, one manifest comment,
154 development acceptance-runner lines, and 235 test lines including
comments and whitespace. The process-control messaging move is size-neutral.

##### Finalization verification on 3 December 2026

| Check | Result |
| --- | --- |
| Repository verification | `./rudra format`, `./rudra analyze`, `./rudra verify all`, and `git diff --check` passed. Eight suites reported 1,829 tests passed and two skipped. The workspace root has no test directory. |
| Signed AOT app on macOS 27.0 (26A428), Apple silicon | The production build and strict signature verification passed. The app exposed both login commands. With the installed app absent, explicit login enable returned 78. Declining startup provisioning returned 69. The app remained absent, with the existing private runtime entries and shared database digest retained. |
| Read-only production acceptance | The signed AOT app planned all seven native resources. The plan required an executable bundle and preserved the observed resources. The fresh scenario blocked because the intended user already had a private runtime. |
| Portable build | The Linux ARM64 AOT cross-build succeeded and bundled an ELF executable and the SQLite shared library. The installed Dart toolchain does not provide a Windows x64 cross-compiler from this host. Windows build and non-macOS runtime acceptance remain unexecuted. |
| Privileged installation and native login | Administrator authorization required a password. Fresh install, repeated production install, managed and login changes on the installed AOT app, uninstallation and reinstall, cross-user checks, System Settings changes, native intervention and actual logins were not executed in this finalization run. |

See the [manual acceptance procedures](../DEVELOPMENT.md#manual-epic-7-acceptance)
for the pending production, cross-user, and graphical session checks.

##### Subsequent developer native acceptance — 3 December 2026

Following the recorded implementation verification, additional
manual native macOS product acceptance was performed by the
developer.

The following scenarios were reported as successfully exercised:

| Scenario | Status |
| --- | --- |
| Fresh native installation | Developer-verified |
| Concurrent frontend synchronization | Developer-verified |
| Repeated automatic login startup | Developer-verified |
| External LaunchAgent unloading | Developer-verified |
| External disabling and re-enabling | Developer-verified |
| Missing executable bundle recovery | Developer-verified |
| Complete uninstallation and purging | Developer-verified |

These results supplement the preceding verification records.

They do not establish that every documented native acceptance
variant has been executed.

The following requirements remain outstanding or require
additional recorded evidence:

- Complete privileged production acceptance matrix.
- Cross-user production acceptance.
- Remaining native intervention and graphical System Settings
  scenarios.
- Remaining actual-login and lifecycle policy variants.
- Native verification across supported macOS versions.
- Linux runtime acceptance.
- Windows build and runtime acceptance.

The Linux ARM64 cross-build remains verified independently
of runtime acceptance.

Executable bundle upgrades remain deferred to release
management.

Outstanding acceptance requirements remain tracked under
Epic 7 and do not block commencement of the read-only
filesystem scanning and analysis capability in Epic 8.

Epic 7 SHALL NOT be represented as having completed all
native and cross-platform acceptance requirements.

## 7. Test architecture and acceptance checklist

Test at the feature's owning boundary. Prefer separate unit, contract, real-persistence integration and process-level tests. Do not expand generic terminal decoder tests for new workflow actions.

- **SDK host unit/contract:** Portable lifecycle orchestration, command routing, state fan-out, typed contracts, cancellation and fake capability adapters; tests cannot depend on macOS APIs.
- **`packages/host` composition:** OS detection, selected adapter/feature registrations, trusted runtime/persistence assembly, no native algorithms and clean disposal.
- **Communication (`packages/communication`):** Default construction, transport substitution, authenticated peers, native endpoint security, concurrent sessions, communication lifecycle and resource disposal.
- **Native host capabilities (`packages/host/lib/src/<capability>/<platform>`):** Trusted identity, instance ownership, process lifecycle, native host capabilities and explicit service management.
- **Plugin/installation contracts:** Multiple independent contributions, duplicate ID/conflict rejection, no side effects on registration, explicit activation and release, inspectable install plans, repeated installation behavior, partial failures and data retention on uninstall.
- **SDK/persistence regression:** Existing state-machine replay, atomic commit, owner uniqueness, expected identity/version, idempotency, rejected/quarantined submission semantics and no publication on rollback.
- **Real host integration:** Two simultaneous Start requests with barriers (not timing sleeps), Start-vs-Stop races, committed change fan-out, failed commit silence and reconnect to verified journal state.
- **Actual process integration:** Separate host, CLI commands and at least two Explorer processes; process termination, competing host startup, socket permission/identity enforcement and no accidental frontend SQLite usage.
- **Explorer integration:** Initial verified display, external live Start/Stop, navigation-vs-notification ordering, stale displayed workflow ID guard, no phantom Active, terminal restoration and subscription cleanup on every exit path.
- **No-write checks:** Absent database stays absent after host/client construction, read, observe, navigation, Quit and Stop selection when no workflow exists. Explicit durable submissions may initialize persistence, including a Stop targeting a known workflow identifier whose absence must be durably recorded as a rejection.

At every completed slice, run formatting, affected tests, full `./rudra verify all`, `git diff --check`, and inspect the resulting commit. Do not mark a behavior implemented or green without the corresponding execution evidence.

## 8. Architectural safeguards and change-impact test

- **SDK first:** Domain semantics, transitions, reducers, journal validation, processing, application operations and portable host contracts/orchestration are implemented once in the SDK.
- **Explicit dependency direction:** `packages/host/<platform>` implements SDK host contracts; `packages/sdk` never imports concrete native host adapters. The SDK consumes `packages/communication`, which remains independent of the SDK, host application and persistence implementations.
- **Hierarchical ownership:** RudraHost constructs and owns Communication by default. Communication constructs and maintains its internal transport and session components. Explicit substitution remains available through contracts, and resource disposal is coordinated by the immediate resource owner.
- **Composition root:** `packages/host` selects concrete capabilities and constructs the configured SDK host. Native algorithms live in their owning features. Domain logic remains in the SDK.
- **Feature-owned native extensions:** Communication infrastructure belongs to the independent communication package. Native host identity and ownership capabilities remain separate from optional `plugins/` and explicit `install/steps/`. New capabilities and installation steps should primarily add code and one registration.
- **No implicit host installation:** Registration, SDK construction, observation and `host.run()` do not install or configure OS services; install/uninstall actions are separate, explicit and auditable.
- **Portability by construction:** Adding Windows or Linux support should involve adapter implementations and composition registration, not edits to portable SDK host behavior.
- **One application execution owner:** RudraHost coordinates authoritative application execution. Host composition owns SQLite, its notification channel and configured native target inspection capabilities. Frontends consume connected RudraSdk services without local execution fallback.
- **Feature isolation:** A future operation such as Pause primarily adds its domain feature, a host-exposed application operation/registration, its frontend feature contribution and isolated tests—not workflow branches throughout generic runners or transport decoders.
- **No premature framework:** Implement only contracts required for the local MVP. Avoid general-purpose RPC, event buses, entity repositories or a second application state hierarchy without concrete need.
- **No hidden policy:** The host coordinates application access and transport; it does not introduce business transition rules or weaken SDK persistence guards.
- **Safety first:** Client visibility never grants permission for cleanup. Destructive actions remain behind the independent authorization and execution gatekeeper.

## 9. Existing work retained and superseded plans

**Implemented baseline retained:** Epic 6A feature-owned Explorer action registration; Epic 6B immutable composite `RudraState`/`WorkflowSnapshot`, typed slices and state-machine replay; Epic 6C.1 `WorkflowApplication` operations; Epic 6C.2 post-commit publisher/subscriber, local observation, validated read-only restoration and associated tests.

**Plan superseded:** Epic 6's planned **6C.3 Explorer-only local observation wiring** is replaced by Epic 7's host-owned application/persistence model and eventual Explorer host-client integration. The earlier host design is promoted from *future direction* to the scope of this epic.

**Historical documents:** Preserve both Epic 6 Markdown files **unchanged** as records of earlier decisions and implementation status. Their prior “6C.3 planned” and “host deferred” statements are historical, not current execution instructions. For new host work, this Epic 7 plan takes precedence; ADR 0006 continues to govern domain and safety invariants. Epic 6's unrelated 6D–6F work remains separate and can be revisited after the host cutover as appropriate.

## 10. Working procedure and documentation rules

1. Inspect the latest pushed repository state before each slice; do not implement from stale examples.
2. Agree on public contract ownership, lifecycle and failure behavior before editing code.
3. Work collaboratively with exact file paths and focused BEFORE/AFTER changes by default. Produce bulk apply scripts or ZIPs **only when explicitly requested**.
4. Keep each slice coherent, independently testable and scoped to its responsibility; avoid arbitrary file-by-file micro-slices or broad rewrites.
5. Favor additive feature ownership and explicit composition over modifications to generic infrastructure. Break pre-release interfaces cleanly when required; do not add temporary compatibility machinery without a reason.
6. Write purposeful DartDocs for public and private types, fields,
   constants, constructors and methods. Describe responsibility,
   parameters, return values, meaningful exceptions, resource
   ownership, lifetime and side effects where relevant.

   Independently constructible responsibilities provide meaningful
   usage examples demonstrating their intended composition and
   consumption.

   Nonobvious implementation logic requires explanatory inline
   comments describing why the logic is necessary.

   Complex conditions representing independent invariants,
   native interpretation rules or lifecycle policies should be
   encapsulated in purposefully named private methods with
   appropriate DartDoc.

   Orchestration methods describe what an operation accomplishes.
   Private implementation methods explain how and why individual
   responsibilities are fulfilled.

   Failure diagnostics should identify the specific unsatisfied
   condition where the available evidence permits that distinction.

   Avoid filler, comments that merely narrate syntax and unnecessary
   method extraction that makes straightforward code harder to read.
7. Keep SDK contract tests synthetic, component tests feature-local, persistence safety tests backed by real SQLite/Drift and cross-process guarantees proven with actual OS processes.
8. Verify locally, commit, push, then review the updated repository before calling a slice complete.

## 11. Open decisions to resolve within the relevant slice

These are **design checkpoints**, not permission to replace the agreed SDK-first ownership model:

- **7A:** Names/signatures of SDK host runtime, platform contracts and host composition root; minimum registry/required-capability boundaries; macOS socket placement, exclusive ownership mechanism, trusted peer verification and explicit development launch command.
- **7B:** Minimal message envelope, protocol evolution, idempotency-key handling across lost responses and whether command handling is queued or otherwise safely serialized.
- **7C:** Host-stream generation/revision representation, bounded subscriber queues and registered serialization of future typed SDK state slices.
- **7C.3:** Host-backed application capabilities belong beneath the existing `RudraSdk` facade. Shared connection ownership and remote observation remain independently owned SDK infrastructure.
- **7D.1:** Unified SDK composition, host-authoritative target validation, filesystem messaging and bounded result transfer.
- **7D.2:** Trusted production frontend connectivity, authoritative persistence scope and removal of superseded frontend execution dependencies.
- **7E:** Plugin versus install-step contract shapes, registry/installation plan and failure semantics, concrete launchd service/install integration, packaging, restart policy, verification and treatment of unavailable/disabled hosts. A power plugin remains optional and requires an explicit need.

Decide these from inspected code and real platform constraints immediately before implementation. Do not present proposed wire APIs or service mechanics as existing capabilities.

## 12. Reference points

- [Epic 6 — Architectural Realignment](rudra-epic-6-architectural-realignment.md)
- [Epic 6C — Observability and Future Trusted Host Direction](rudra-epic-6c-observability-and-trusted-host-direction.md)
- [ADR 0006 — Event-Sourced Workflow and Reactive SDK Architecture](../decisions/0006-event-sourced-workflow-architecture.md)
- [`WorkflowApplication`](../../packages/sdk/lib/src/workflow/application/workflow_application.dart)
- [`WorkflowStateObserver`](../../packages/sdk/lib/src/workflow/observation/workflow_state_observer.dart)
- [`RudraState`](../../packages/sdk/lib/src/state/rudra_state.dart)
- [`RudraSqlitePersistence`](../../packages/persistence/sqlite/lib/src/sqlite_persistence.dart)
- [`ProductSdkComposition`](../../apps/cli/lib/src/composition/product_sdk_composition.dart)
- [`ExplorerRunner`](../../apps/cli/lib/src/features/explorer/application/explorer_runner.dart)

**Guiding acceptance criterion:** The SDK owns portable host behavior, capability contracts and extension registries; native implementations live inside the host capabilities, and `packages/host` composes them for the SDK runtime. Independent frontends then share one trusted application/persistence owner and react to verified committed state. Neither registration nor `run()` implicitly installs operating-system services.

##### Final native acceptance — 3 December 2026

Environment: macOS 27.0 (26A428), Apple silicon.

| Scenario | Result |
| --- | --- |
| Fresh installation | Passed — all 11 required stages |
| Existing installation regression | Passed — all 9 required stages |
| Different valid signed bundle | Replacement rejected with exit 78 |
| Incomplete installed bundle | Verification, startup and login registration rejected with exit 78 |
| Bundle restoration | Signature and installation verification passed |
| Unauthorized foreground startup | Rejected with exit 70 |
| Second-user provisioning | Passed |
| Ordinary-user verification | Passed after refreshing login sessions |
| Concurrent per-user hosts | Passed |
| Independent workflow ownership | Passed |
| Machine-wide installation contention | Passed — exit 75 |
| Cross-user login unregistration | Passed |
| Cross-user uninstallation | Passed |
| Shared resource preservation | Passed |
| Second-user reinstallation | Passed |
| Independent workflow restoration | Both original workflow identities and roots preserved |

Both native acceptance flows used the same retained production
artifact.

No implementation defects were discovered during the final
native acceptance scenarios.

A composition test isolation defect discovered during regression
verification was corrected in commit 697f8b0.

The unauthorized-user scenario was exercised before second-user
provisioning. A separate third-account test during concurrent
host execution was not performed. Independent database
readability and client rejection results were not recorded.

Epic 7 is complete.

Additional operating-system versions, cross-platform runtime
acceptance and executable bundle upgrades remain future
verification and release-management responsibilities.