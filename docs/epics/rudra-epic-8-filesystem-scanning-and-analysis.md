# Rudra — Epic 8: Filesystem Scanning and Analysis

**Status:** In progress
**Created:** 3 December 2026
**Updated:** 5 December 2026
**Repository:** https://github.com/ibrahimab/rudra
**Planning baseline:** `0acdf0a93482695f0a589ed523a71771b8a50ceb`
**Predecessor:** [Epic 7 — Centralized Host and Frontend Synchronization](rudra-epic-7-centralized-host-and-frontend-synchronization.md)
**Architectural authority:** [ADR 0009 — Filesystem Scanning and Analysis](../decisions/0009-filesystem-scanning-and-analysis.md)

## 1. Purpose

Deliver Rudra's first end-to-end filesystem scanning and
analysis capability.

The initial product operation identifies up to ten largest regular
files in a user-specified filesystem scope. The standalone command
accepts an absolute directory or regular-file path.

The provisional CLI interface is:

    ./rudra scan /absolute/path

Production scanning executes through the authoritative host
using portable SDK application behavior and the configured
native target inspection capability. Analysis is an independent
capability composed by scanning.

The resulting report is persisted and presented through the
connected frontend.

## 2. Established Foundations

Epic 8 builds upon the existing architecture rather than
replacing it.

Established capabilities include:

- Portable filesystem target contracts.
- Native macOS filesystem metadata inspection.
- Streaming directory enumeration.
- Typed filesystem observations and inspection issues.
- Mandatory connected SDK execution.
- Authenticated bidirectional communication.
- Authoritative per-user host execution.
- Event-sourced workflow management.
- Reactive frontend synchronization.
- Host-owned machine-wide SQLite persistence.
- Modular feature-first CLI architecture.
- Native host provisioning and lifecycle management.

Relevant existing implementation points include:

- `TargetInspector`
- `FilesystemEntry`
- `FilesystemMetadata`
- `FilesystemIdentity`
- `MacOsTargetInspector`
- `DarwinDirectoryReader`
- `DarwinLStat`
- `FilesystemApplication`
- `FilesystemObservation`
- `FilesystemService`
- `RudraSdk`
- `RudraHost`
- `ApplicationMessagingModule`
- `ApplicationRequestContext`
- `StatePublication`
- `RudraSqlitePersistence`
- `RudraCliModule`

Outstanding Epic 7 native and cross-platform acceptance
requirements remain recorded in the predecessor epic.

They SHALL NOT be represented as completed merely because
Epic 8 implementation has begun.

## 3. Architectural Objective

Establish the following application pipeline:

    Immutable scan job specification
        |
    Requested scope and selection declarations
        |
    Scope resolution (tree shaking; no filesystem I/O)
        |
    Effective traversal scope
        |
    Incremental traversal <-> Target inspection
        |                       (portable native resource contracts)
    Filesystem observations
        |
    Analysis orchestration and consumer-specific filtering
        |
    Analytical consumers
        |
    Immutable analytical artifacts
        |
    Analysis report + traversal coverage + scan execution metadata
        |
    Connected frontend presentation

Traversal policies are evaluated during traversal; inspection
supplies the facts required for those decisions. Observation
filtering is separate from directory descent.

A scan supplies observations to explicitly composed analytical
consumers. The job and scope do not depend on workflow or frontend
selection state.

The four foundational capabilities are scope composition, tree
shaking, traversal and analysis. Each is independently reusable.
Scanning is the composite SDK application feature consuming them.
The initial analytical implementation provides one largest-files
analyzer. Epic 8C adds execution telemetry and presentation without
coupling these capabilities to a frontend.

Subsequent analyzers should consume the same observation
stream where their requirements permit it.

Individual filesystem observations remain within the host's
execution boundary.

Frontends receive bounded execution telemetry and finalized analytical
reports through the SDK.

## 4. Scope

### 4.1 Included

- Independent scan identity and lifecycle.
- Immutable scan job specification and effective traversal scope.
- Absolute directory and regular-file root validation.
- Portable selection semantics and pure scope tree shaking.
- Incremental scope-guided recursive traversal.
- Native traversal boundary enforcement.
- Symbolic-link no-follow policy.
- Root-filesystem boundary enforcement.
- Typed traversal exclusions and inspection issues.
- Complete and partial coverage representation.
- Bounded-memory largest-files analysis.
- Logical and allocated size representation.
- Immutable typed analytical artifacts.
- Analysis report construction.
- Durable scan and artifact persistence.
- Idempotent scan admission.
- Cooperative cancellation.
- Interrupted-scan reconciliation.
- Reactive progress observation.
- Connected SDK operations.
- Standalone CLI presentation.
- Native correctness and responsiveness verification.

### 4.2 Excluded

- Explorer scan-target selection.
- Workflow-associated scan operations.
- Cross-frontend scan-target selection synchronization.
- Scan scheduling and prioritization.
- Multiple concurrent scans for one user.
- Resumable traversal checkpoints.
- Cross-filesystem traversal configuration.
- Intelligent analysis, contextual enrichment and automated
  candidate marking; their plugin design is deferred.
- Dynamic analyzer plugin discovery.
- General-purpose analysis middleware.
- Duplicate-file detection.
- Development environment classification.
- Cleanup recommendations.
- Physical reclaimable-storage accounting.
- Cleanup planning and authorization.
- Quarantine and destructive execution.

Explorer integration belongs to Epic 9.

## 5. Proposed Feature Ownership

The following structure represents intended responsibility
boundaries rather than an exhaustive file inventory.

    packages/sdk/lib/src/
      filesystem/
        application/
        filesystem_capabilities.dart
      scanning/
        application/
        lifecycle/
        observation/
        persistence/
        messaging/

    packages/scope/
    packages/tree_shaking/
    packages/traversal/
    packages/analysis/
      lib/
        rudra_analysis.dart
        src/
          analyzer.dart
          analyzer_orchestrator.dart
          analytical_artifact.dart
          analysis_report.dart
          analyzers/
            largest_files/

    packages/targets/contracts/
    packages/targets/inspection/
    packages/platform/macos/

    packages/persistence/sqlite/lib/src/
      features/
        scanning/
        analysis/

    packages/host/lib/src/
      composition/

    apps/cli/lib/src/features/
      scanning/
        cli/
        application/
        presentation/

Concrete directories and types SHALL be introduced only
when required by an implementation slice.

The scope, tree-shaking, traversal and analysis packages
independently own their respective foundational capabilities.

The SDK exposes these capabilities and owns their composition
within application behavior.

Scanning consumes these capabilities rather than implementing
their internal algorithms.

Target inspection adapters own native traversal mechanics.

The host composition selects and supplies concrete platform
and persistence capabilities.

The CLI owns arguments, user interaction and presentation.

## 6. Implementation Slices

### 8.0 — Architectural decisions and documentation

**Status:** In progress

Establish:

- ADR 0009.
- Epic 8 implementation boundaries.
- Implementation sequence and acceptance criteria.
- Architecture document alignment.
- Epic 7 acceptance ledger reconciliation.

Completion requires developer review and repository
verification.

### 8A — Scope-guided filesystem traversal

**Status:** Completed and locally verified

Deliver scope resolution, portable traversal contracts, native macOS
mechanics and incremental traversal as one cohesive implementation
slice, using existing filesystem inspection and observation concepts.

Implementation responsibilities:

- Immutable requested and effective traversal scope contracts.
- Selection inheritance, explicit exclusions and descendant
  re-inclusion with partially selected ancestors.
- Pure, deterministic, idempotent tree shaking of selection
  declarations using target-native path semantics.
- Explicit distinction between default full scope and an empty
  explicit selection.
- Verified base and selected-root establishment for directories
  and regular files.
- Portable native traversal resource contracts and ownership.
- Descriptor-relative macOS traversal and inspection mechanics.
- Incremental depth-first traversal with composed policies.
- Ignoring excluded entries without inspecting or enumerating
  them, except verified ancestor access to a re-included descendant.
- Symbolic-link no-follow policy; links may be observed as entries.
- Root-filesystem boundary enforcement.
- Directory resource budgeting.
- Cancellation cooperation and confirmed resource disposal.
- Typed inspection issues and policy exclusions.
- Coverage representation relative to the effective scope.

Keep the scan job lifecycle, analyzers, persistence, messaging and
CLI integration in their existing subsequent epic slices. Workflow
selection interaction and intelligent plugins remain deferred.
Use scanning terminology (visit, descend, ignore, inspect); pruning
belongs to future cleanup functionality.

The existing immediate filesystem inspection capability remains
available through `TargetInspector`.

Scope-guided traversal uses a separate portable `TargetTraversal`
capability.

The native macOS implementation establishes verified roots and
performs descriptor-relative child inspection and directory
acquisition.

Native directory resources remain independently owned and
explicitly disposed.

Original selection declaration spellings are retained for native
alias verification independently of effective scope reduction.

The initial traversal implementation enforces the established
filesystem boundary and configured directory resource limits.

Resource exhaustion produces incomplete coverage rather than
silently terminating traversal.

Detected directory replacement, changed ancestry or ambiguous
native path equivalence prevents continued traversal of the
affected branch.

Native containment verification is not atomic across the
filesystem namespace.

Native mechanics SHALL remain behind portable contracts.

Verification:

- Pure scope resolution, selection inheritance, explicit exclusions,
  re-inclusion, redundant declarations and explicit empty scope.
- Determinism, idempotence and target-native path ancestry.
- Ignored branches are not inspected or recursively enumerated;
  newly discovered siblings outside a re-inclusion remain ignored.
- Empty and nested directory trees.
- Wide and deeply nested directory trees.
- Single regular-file roots and non-regular filesystem entries.
- Symbolic-link cycles.
- Symbolic-link root rejection.
- Root ancestor resolution.
- Directory replacement during traversal.
- Filesystem boundary exclusion.
- Unavailable filesystem identity.
- Inaccessible descendants.
- Entries disappearing during traversal.
- Enumeration failures after successful observations.
- Cancellation and resource disposal.
- Directory resource-budget enforcement.

### 8B — Independent analytical capability

**Status:** Completed and locally verified

`rudra_analysis` consumes portable filesystem observations without
depending on scope, tree shaking, traversal, scanning, SDK, host,
persistence or CLI implementation.

Implemented:

- Operation-local analyzers with synchronous or asynchronous consumption.
- Explicit composition and sequential delegation by `AnalyzerOrchestrator`.
- Terminal finalization and failure propagation without a successful report.
- Immutable analytical artifacts and `AnalysisReport`, with typed retrieval
  and multiple artifacts of the same type.
- Analytical completeness independent of traversal coverage.
- Configurable positive candidate limit (default ten) and bounded min-heap.
- Deterministic logical-size ranking and exact path tie-breaking.
- Public SDK exports and development-only largest-files playground.

Allocated size and filesystem identity are retained when available.
Missing logical sizes reduce analytical completeness; inspection
failures belong to traversal coverage. Missing allocated size or
identity does not independently make logical-size ranking incomplete.

The report contains artifacts only, not scan identity, scope, policy,
observation interval or persistence information. A completed traversal
with partial coverage may produce a report; cancellation or fatal
failure must not be presented as a successfully finalized examination.

The development playground composes the four capabilities directly:

    ./rudra playground largest-files /absolute/path

Verification:

- Empty candidate sets.
- Fewer than ten candidates.
- Exactly ten candidates.
- More than ten candidates.
- Ascending and descending observation order.
- Equal-sized candidates.
- Missing logical size.
- Missing allocated size.
- Non-regular entries.
- Hard-linked paths.
- Immutable results.
- Bounded candidate retention.
- Multiple consumers sharing one traversal.
- Independent analyzer state across executions.
- Synchronous and asynchronous consumption and failure propagation.
- Lifecycle enforcement, immutable reports and typed artifact retrieval.
- Independent full-sort reference tests and large incremental inputs.
- Public SDK exports and development-only CLI dispatch.

### 8C — Execution Telemetry and Presentation

**Status:** Initial telemetry verified; independent diagnostic refinement pending verification

Introduce execution-local telemetry, independent inspection diagnostics and
a live CLI activity display in the largest-files development playground
before implementing composite scanning.

The SDK telemetry feature owns its source, execution lifecycle, measurement
accumulator, monotonic sampler, snapshot publisher, immutable snapshot, typed
application-state contribution and strict codec. The source delegates bounded
latest-value observation and retains exclusive execution ownership. Snapshot
validation uses explicitly registered feature-owned rules and structured
aggregate diagnostics.
The local playground coordinates telemetry and inspection diagnostic slices
and reuses independent observation consumers. Ordinary telemetry snapshots
are paced at 250 ms; diagnostics publish changed values at their own 250 ms
interval. The CLI renders independently at 80 ms. The execution owner
establishes terminal outcomes after traversal disposal and analytical
finalization and finalizes diagnostics before terminal presentation.
The CLI uses reusable terminal widgets and a bounded inline redraw region,
with noninteractive summary output. Live throughput uses the latest
measurement interval; terminal throughput uses the execution-wide average.
Presentation owns a nonnegative dimensionless animation phase, independent
of measurements. Terminal geometry and ANSI control encoding are reusable
rendering capabilities. The renderer conservatively abandons cursor-relative
redraw after detected geometry changes or uncertain partial writes.

Live diagnostics retain exact aggregates for distinct failed path, operation
and category identities. The presenter allocates rows to categories and
operations before requesting adaptive grouping. A pure prefix-forest
algorithm greedily refines groups using discounted location utility, within
each operation's path-row budget. Exact paths remain when they fit; otherwise
disjoint groups distinguish direct and descendant failure counts. The fixed
eight-row live breakdown shows category and operation totals, selected
location rows and omitted failure counts. The underlying records are retained
for future expansion. No chronological issue history or successful
entry inventory is retained. Production-scale diagnostic storage, transport
budgeting and interactive expansion remain deferred.

Manual acceptance of the initial telemetry implementation observed 1,096,637
entries and 492 permission-denied inspection issues. Execution completed,
traversal coverage was incomplete, and analysis completed over the observed
entries. Denying a macOS iCloud access request during the run motivated live
diagnostic explanations. The aggregate output did not establish the precise
permission policy responsible for each failure. A subsequent anonymized trace
recorded 492 distinct directory-opening failures, all native `openat` calls
returning `EPERM`, with no failed path in an active traversal stack or beneath
another denied path. Two subtrees accounted for 437 failures. The evidence
supports retaining the existing traversal behavior rather than pruning
accessible ancestors. The budget-aware grouping refinement requires its own
automated and manual verification.

Extensible composite SDK state is an architectural prerequisite. The SDK
coordinates independently owned immutable slices through `coordinate_state`,
`RudraState` and the existing publication pipeline. An explicit host
composition binds each required source and shares its registered codec with
state messaging. Tests exercise two synthetic domains alongside workflows
through connected observation and fresh reads. Independent publication
leaves workflow replay, journals and versions under workflow ownership.

Requirements:

- Accumulate from existing `FilesystemObservation` values independently
  of analytical algorithms and terminal presentation. Track successfully
  consumed entries, regular files, directories, inspection issues, known
  logical sizes, missing logical sizes, elapsed time, observation
  throughput, the latest observed path, activity and terminal outcome.
- Report activity and observed measurements when total work is unknown.
- Control measurement, immutable snapshot publication and rendering at
  separate frequencies. Keep retained state and pending delivery bounded.
- Preserve traversal safety, incremental processing, deterministic analytical
  results and existing resource ownership.
- Represent completion, cancellation and execution failure as terminal values
  in the telemetry capability. Keep the final outcome available according
  to the owning execution lifecycle even when intermediate updates coalesce.
- Retain the existing finalized traversal and analysis report presentation.
- Exercise portable coordination locally with a typed projection of the
  playground's inputs and a bounded renderer. The playground uses a
  development-only entry point and has no workflow state or host lifecycle.

Verify telemetry semantics, rendering, lifecycle, bounded state,
unchanged analytical outcomes and development-only integration with isolated
unit and integration tests. In host-connected scanning, bind the owner-scoped
telemetry snapshots and their typed codec through `StateSliceSource`. Register
the corresponding `StateSliceCodec` at SDK composition and export the
telemetry state and key. Consumers select the telemetry slice from
`RudraSdk.observe_state()`.

Scan identity, admission, persistence, host messaging, production scan
commands and execution optimization remain outside this slice.

### 8D — Scan lifecycle and application orchestration

**Status:** Pending

Compose recursive traversal and analytical consumers into
an independent scan application capability.

Implement:

- Scan identity and immutable request binding.
- Trusted owner scoping.
- Lifecycle transition rules.
- Idempotent admission semantics.
- Single-active-scan admission.
- Cooperative cancellation.
- Execution resource ownership.
- Bounded issue aggregation.
- Transient progress snapshots.
- Final report construction.
- Portable persistence contracts.

Use synthetic inspection and persistence substitutes for
portable application tests.

Verification:

- Successful completion.
- Partial report completion.
- Fatal execution failure.
- Competing admission.
- Duplicate admission.
- Conflicting admission identity.
- Cancellation before execution.
- Cancellation during traversal.
- Cancellation racing successful completion.
- Execution resource disposal.
- No workflow lifecycle or version changes.

### 8E — Durable scan and artifact persistence

**Status:** Pending

Extend the existing host-owned SQLite persistence context
with feature-owned scan and analysis persistence adapters.

Implement:

- Scan record persistence.
- Immutable artifact persistence.
- Owner-scoped status and report retrieval.
- Durable idempotent admission.
- Atomic terminal completion.
- Versioned artifact serialization.
- Interrupted-scan reconciliation.
- Database schema migration.

Determine the exact storage representation from the
established contracts.

Do not introduce a separate report table unless its
responsibility requires independent persistence.

Verification:

- Migration from the current schema.
- Preservation of existing workflow history.
- Owner isolation through application operations.
- Durable admission identity.
- Atomic scan and artifact commitment.
- Transaction rollback.
- Lost-response reconciliation.
- Host interruption recovery.
- Historical report restoration.
- No per-observation journal or database growth.
- No implicit storage initialization from status reads.

### 8F — Host execution and connected SDK integration

**Status:** Pending

Expose scanning through the authoritative host and
connected SDK.

Implement:

- Feature-owned messaging registration.
- Typed scan requests and outcomes.
- Scan admission and status retrieval.
- Reactive progress observation.
- Cancellation requests.
- Active scan discovery.
- Finalized report retrieval.
- Reconnection behavior.
- Host shutdown coordination.

Reuse existing communication and application messaging infrastructure.
Register the owner-scoped telemetry source and codec at host composition
and its matching codec at SDK composition. Reuse bounded state publication
and subscriber coalescing.
Define terminal outcome visibility using the owning scan lifecycle.

Determine the required execution isolation through
host responsiveness verification.

Verification:

- Authenticated scan admission.
- Owner-scoped scan operations.
- Multiple connected observers.
- Late observer attachment.
- Slow observer behavior.
- Frontend disconnection during execution.
- Reconnection without repeated admission.
- Cancellation from an independent frontend.
- Concurrent directory and workflow operations.
- Host shutdown during scanning.
- Native execution responsiveness.
- Complete resource disposal before ownership release.

### 8G — Standalone CLI scan command

**Status:** Pending

Expose the first standalone product operation:

    ./rudra scan /absolute/path

Introduce a feature-owned CLI module and presentation
components.

Implement:

- Absolute directory or regular-file argument handling.
- Connected scan admission.
- Scan identifier presentation.
- Reactive progress presentation.
- Explicit cancellation interaction.
- Complete and partial report presentation.
- Typed exit-code translation.
- Safe filesystem-path rendering.

The CLI SHALL NOT implement traversal, analytical ranking
or authoritative lifecycle behavior.

Progress SHALL NOT display an unsupported completion
percentage.

Non-interactive output SHALL remain usable without terminal
animation or control sequences.

Verification:

- Missing and invalid arguments.
- Unavailable host.
- Successful complete report.
- Successful partial report.
- Admission conflict.
- Explicit cancellation.
- Frontend disconnection.
- Terminal control characters in filenames.
- Non-interactive output.
- Resource and terminal restoration.

### 8H — Native acceptance and performance verification

**Status:** Pending

Verify the complete scanning capability using an actual
macOS host and independent frontend processes.

Create controlled native acceptance fixtures containing:

- Known regular-file rankings.
- Empty and nested directories.
- Sparse files.
- Equal-sized files.
- Hard-linked files.
- Symbolic links and cycles.
- Inaccessible directories.
- Mounted filesystem boundaries where available.
- Concurrently changing filesystem entries.
- Large directory populations.

Verify:

- Correct final top-ten ranking.
- Logical and allocated size distinction.
- Explicit coverage reporting.
- Correct policy exclusions.
- Bounded analyzer memory.
- Bounded traversal resources.
- Host responsiveness.
- Cancellation and shutdown.
- Independent frontend observation.
- Durable report retrieval.
- Interrupted-scan reconciliation.
- No unintended mutation of inspected content.
- No scan observations in workflow history.

Record actual elapsed time, observation throughput and
resource consumption for representative native fixtures.

Performance thresholds SHALL be established from measured
behavior and product requirements rather than arbitrary
claims.

Native scenarios that cannot be executed remain explicitly
outstanding.

## 7. Architectural Safeguards

### 7.1 SDK-first execution

All application behavior remains portable SDK functionality.

Native adapters supply filesystem facts and traversal
mechanics.

Frontends consume connected application capabilities.

### 7.2 Workflow independence

Standalone scanning SHALL NOT require or modify a workflow.

The existing workflow state machine and journal SHALL NOT
become a scan progress mechanism.

### 7.3 Read-only safety

Scanning and analysis SHALL NOT modify inspected content.

Analytical findings do not constitute cleanup authorization.

### 7.4 Bounded operation

Traversal, analysis, diagnostic collection and progress
delivery SHALL avoid unbounded resource consumption.

### 7.5 Explicit composition

Introduce extension contracts only when required by
concrete feature behavior.

Avoid speculative plugin frameworks and generalized
infrastructure abstractions.

### 7.6 Historical observation semantics

Reports describe historical observations.

Complete coverage does not imply an atomic filesystem
snapshot or continuing filesystem identity.

### 7.7 Persistence trust

Report persistence remains subject to ADR 0008's cooperative
machine-wide persistence trust model.

Application ownership scoping does not establish direct
database confidentiality between authorized users.

## 8. Testing Architecture

Tests SHALL remain isolated by feature and owning boundary.

Portable unit tests SHALL NOT require macOS native APIs.

Native adapter tests verify actual operating-system
inspection and traversal guarantees.

Persistence integration tests use real SQLite transactions
and migration behavior.

Host integration tests exercise authenticated independent
communication sessions.

CLI tests verify argument handling, interaction and
presentation without duplicating domain tests.

Native acceptance verifies actual filesystem and
cross-process behavior.

Existing tests SHALL NOT be broadly reorganized solely
to accommodate new features.

## 9. Implementation Conventions

Continue the established collaborative implementation
procedure.

1. Inspect the latest pushed repository state.
2. Agree on the slice's contracts and responsibilities.
3. Preserve established architectural boundaries.
4. Implement cohesive, independently verifiable changes.
5. Provide comprehensive DartDoc.
6. Include meaningful usage examples for independently
   constructible responsibilities.
7. Document parameters, return values, exceptions, resource
   ownership, lifetime and side effects where applicable.
8. Explain non-obvious implementation logic through
   purposeful comments.
9. Keep tests feature-owned.
10. Run targeted verification of added, modified and removed
    functionality and affected consumers. Reserve full workspace
    verification for epic closure or foundational changes that
    warrant it.
11. Review, commit and push.
12. Inspect the resulting repository state before beginning
    the next slice.

Use PascalCase types and snake_case variables and methods.

Prefer composition and narrowly scoped responsibilities.

Follow the documentation and verification standards
established in `docs/DEVELOPMENT.md`.

## 10. Open Implementation Decisions

The following decisions remain scoped to their respective
implementation slices:

- 8C: Measurement and snapshot cadence, execution-local terminal outcome
  retention and terminal presentation lifecycle.
- 8D: Exact lifecycle transitions and cancellation
  arbitration.
- 8E: Storage schema and versioned artifact representation.
- 8F: Connected telemetry publication cadence and execution isolation.
- 8G: Cancellation and conflict exit codes.
- 8H: Measured performance and resource thresholds.

These are implementation checkpoints, not permission to
reverse ADR 0009's architectural decisions.

### Deferred execution optimization

Defer throughput optimization until representative workloads can be
measured. Preserve bounded memory, incremental observations, independent
execution state, shared traversal, determinism and ownership boundaries.

Potential work includes batched observation delivery, native macOS bulk
metadata acquisition (`getattrlistbulk`), safe amortization of ancestor-chain
verification, parallel traversal, worker isolates and native threads,
bounded asynchronous producer-consumer queues, parallel analytical reduction
and merging, and workload-specific throughput benchmarking.

Repeated ancestor-chain verification during native enumeration and
individual inspection may be a significant cost; this is an unmeasured
engineering hypothesis. Preserve existing traversal safety guarantees.
8B did not change the traversal execution model or native inspection
strategy. 8C does not introduce execution optimizations merely to animate
progress.

## 11. Acceptance Criteria

Epic 8 is complete when:

- The standalone scan command executes through the
  connected SDK and authoritative host for directories and files.
- Scope resolution tree shakes selection declarations without
  filesystem I/O and traversal ignores out-of-scope branches.
- Recursive traversal obeys documented boundary policies.
- The ten largest observed regular files are correctly
  ranked by logical size.
- Allocated size is distinguished where available.
- Analysis does not retain the complete observation stream.
- Traversal coverage and analytical completeness are represented separately.
- Live progress is truthful for unknown workloads and leaves the final
  analytical result unchanged.
- Progress is observable through the connected SDK.
- Cancellation and interruption have truthful outcomes.
- Finalized reports survive host termination and restart.
- Workflow history remains unaffected by standalone scans.
- Existing repository verification passes.
- Native acceptance results are recorded accurately.

Unsupported or unexecuted platform scenarios remain
explicitly documented.

## 12. Guiding Change-Impact Test

Adding a new analyzer should primarily require:

- A new analytical consumer.
- Its typed analytical artifact.
- Its serialization and presentation contributions.
- Explicit composition.
- Isolated feature tests.

It should not require rewriting recursive traversal,
native target inspection, generic communication
infrastructure or the workflow state machine.
