# Rudra — Epic 8: Filesystem Scanning and Analysis

**Status:** Planned
**Created:** 3 December 2026
**Updated:** 3 December 2026
**Repository:** https://github.com/ibrahimab/rudra
**Planning baseline:** `0acdf0a93482695f0a589ed523a71771b8a50ceb`
**Predecessor:** [Epic 7 — Centralized Host and Frontend Synchronization](rudra-epic-7-centralized-host-and-frontend-synchronization.md)
**Architectural authority:** [ADR 0009 — Filesystem Scanning and Analysis](../decisions/0009-filesystem-scanning-and-analysis.md)

## 1. Purpose

Deliver Rudra's first end-to-end filesystem scanning and
analysis capability.

The initial product operation identifies the ten largest
regular files encountered recursively within a user-specified
directory.

The provisional CLI interface is:

    ./rudra scan /absolute/path

Scanning and analysis execute through the authoritative host
using portable SDK application behavior and the configured
native target inspection capability.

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

    Target inspection
        |
    Filesystem observation
        |
    Recursive traversal
        |
    Analysis orchestration
        |
    Analytical consumers
        |
    Immutable analytical artifacts
        |
    Analysis report
        |
    Connected frontend presentation

A scan supplies observations to explicitly composed analytical
consumers.

The initial implementation provides one largest-files analyzer.

Subsequent analyzers should consume the same observation
stream where their requirements permit it.

Individual filesystem observations remain within the host's
execution boundary.

Frontends receive bounded progress information and finalized
analytical reports.

## 4. Scope

### 4.1 Included

- Independent scan identity and lifecycle.
- Absolute directory root validation.
- Incremental recursive traversal.
- Native traversal boundary enforcement.
- Symbolic-link exclusion.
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
        traversal/
      scanning/
        application/
        lifecycle/
        observation/
        persistence/
        messaging/
      analysis/
        analyzers/
          largest_files/
        artifacts/
        reports/
        persistence/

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

The SDK owns portable traversal policy and application
behavior.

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

### 8A — Recursive filesystem traversal

**Status:** Pending

Establish a portable recursive traversal capability using
existing filesystem inspection and observation concepts.

Implementation responsibilities:

- Verified root establishment.
- Native traversal resource contracts where required.
- Incremental depth-first traversal.
- Symbolic-link exclusion.
- Root-filesystem boundary enforcement.
- Directory resource budgeting.
- Cancellation cooperation.
- Typed inspection issues and policy exclusions.
- Coverage representation.

The current native inspection implementation uses pathname
metadata inspection and no-follow directory opening.

These operations do not independently establish protection
against intermediate pathname substitution.

Investigate descriptor-relative traversal and verified
directory identity before claiming recursive containment.

Native mechanics SHALL remain behind portable contracts.

Verification:

- Empty and nested directory trees.
- Wide and deeply nested directory trees.
- Regular and non-regular filesystem entries.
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

### 8B — Analysis contracts and largest-files analyzer

**Status:** Pending

Establish minimal analytical consumer contracts and
operation-local analyzer ownership.

Implement:

- Observation consumption.
- Bounded min-heap candidate retention.
- Deterministic ranking and tie-breaking.
- Immutable largest-files artifacts.
- Portable report representation.
- Multiple explicitly composed analytical consumers.

The default ranking metric is logical file size.

Allocated size is retained when available.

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
- Independent analyzer state across scans.

### 8C — Scan lifecycle and application orchestration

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

### 8D — Durable scan and artifact persistence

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

### 8E — Host execution and connected SDK integration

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

Reuse existing communication and application messaging
infrastructure.

Scan progress remains independent of workflow commit
publication.

Establish bounded progress publication, subscriber
coalescing and terminal outcome visibility.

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

### 8F — Standalone CLI scan command

**Status:** Pending

Expose the first standalone product operation:

    ./rudra scan /absolute/path

Introduce a feature-owned CLI module and presentation
components.

Implement:

- Absolute directory argument handling.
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

### 8G — Native acceptance and performance verification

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
10. Run repository verification.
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

- 8A: Portable native traversal resource contracts,
  descriptor-relative mechanics, root resolution and
  exact containment guarantees.
- 8A: Directory resource limits and exhaustion behavior.
- 8B: Analyzer interfaces and typed artifact composition.
- 8C: Exact lifecycle transitions and cancellation
  arbitration.
- 8D: Storage schema and versioned artifact representation.
- 8E: Progress publication frequency, execution isolation
  and subscription implementation reuse.
- 8F: Cancellation and conflict exit codes.
- 8G: Measured performance and resource thresholds.

These are implementation checkpoints, not permission to
reverse ADR 0009's architectural decisions.

## 11. Acceptance Criteria

Epic 8 is complete when:

- The standalone scan command executes through the
  connected SDK and authoritative host.
- Recursive traversal obeys documented boundary policies.
- The ten largest observed regular files are correctly
  ranked by logical size.
- Allocated size is distinguished where available.
- Analysis does not retain the complete observation stream.
- Complete and partial coverage are clearly represented.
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