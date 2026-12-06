# ADR 0009 — Filesystem Scanning and Analysis

**Status:** Accepted
**Date:** 3 December 2026
**Related:** ADR 0002, ADR 0003, ADR 0004, ADR 0006, ADR 0007, ADR 0008
**Implementation:** In progress — Epic 8A and 8B completed and locally
verified. Composite SDK state coordination is in place. Epic 8C
execution telemetry and presentation remains planned.

## 1. Context

Rudra provides platform-independent filesystem inspection through
portable target contracts and platform-specific inspection adapters.

The connected SDK exposes filesystem inspection and workflow
operations through an authoritative host.

Existing filesystem inspection supports immediate directory
enumeration and individual filesystem observations.

Rudra must extend these capabilities to support recursive filesystem
scanning and analysis without coupling traversal to individual
analytical requirements, workflow lifecycles or frontend
presentation.

The initial analytical capability identifies up to ten largest
regular files within a user-specified filesystem scope. A standalone
scan accepts an absolute directory or regular-file path.

Future analytical capabilities should be able to consume the same
filesystem observations without requiring repeated traversal.

## 2. Decision

Scope resolution, filesystem traversal, inspection, observation,
scan execution, analysis, analytical artifacts, reporting and
frontend presentation SHALL remain distinct responsibilities.

Scanning and analysis are read-only capabilities. Scanning is a composite
SDK application feature; analysis is an independent foundational capability.

Neither scanning nor analysis grants filesystem mutation or cleanup
authorization.

The SDK owns portable scanning behavior and exposes the independent
foundational capabilities through its public API.

The authoritative host executes that behavior using the configured
target inspection capability.

Connected frontends consume scan operations, progress snapshots and
analysis reports through the SDK.

Production frontends SHALL NOT perform independent scanning or analysis.
Development-only playground experiments may directly compose foundational
capabilities without creating an alternative production execution path.

## 3. Architectural Responsibilities

### 3.1 Filesystem inspection

Filesystem inspection obtains available facts about individual
filesystem entries and directory contents.

Platform-specific inspection implementations translate native
filesystem metadata and failures into portable target contracts.

Native inspection SHALL NOT implement analytical policy.

Existing target contracts and inspection implementations SHALL
be reused and extended where necessary.

### 3.2 Filesystem observation

A filesystem observation represents an observed filesystem entry
or an inspection issue.

Observations describe facts obtained during inspection.

An observation does not express a cleanup recommendation, user
decision or authorization.

Individual observations may be consumed incrementally without
being retained after consumption.

### 3.3 Filesystem scanning

A scan executes an immutable job specification describing the
requested scope, traversal policies and analytical operations.
The specification is independent of the frontend or workflow
that supplied it and of mutable execution resources.

Scope resolution derives an effective traversal scope from
selection declarations before recursive traversal begins.
Traversal visits that scope incrementally. Inspection obtains
filesystem facts independently of traversal orchestration.

The scanning application owns the coordination of filesystem
scope resolution, traversal and analytical operations.

Filesystem scope composition, tree shaking, traversal and analysis
SHALL be independently reusable capabilities.

Their implementation responsibilities belong to:

- `rudra_scope`: filesystem selection composition and immutable
  requested and effective scope contracts.
- `rudra_tree_shaking`: pure resolution of selection inheritance
  and elimination of redundant declarations.
- `rudra_traversal`: incremental scope-guided filesystem traversal,
  traversal policies, resource budgeting, cancellation cooperation,
  exclusions and coverage accounting.
- `rudra_analysis`: incremental observation-driven analysis and
  immutable analytical artifact composition.

These capabilities SHALL remain independent of scan jobs,
workflow state and frontend state. Scope composition, tree shaking and
traversal SHALL remain independent of analytical operations.

The SDK exposes and composes these capabilities for authoritative
application execution.

Traversal consumes an effective scope without depending on
the implementation of tree shaking.

Native traversal mechanics and resource ownership SHALL remain
behind portable target contracts; filesystem observation data
SHALL NOT own native traversal resources.

The scanner SHALL NOT contain analyzer-specific ranking,
classification or recommendation logic. Analytical filtering
of observations is distinct from deciding whether to descend
into a directory.

### 3.4 Filesystem analysis

Analysis is an independently reusable foundational capability
implemented by `rudra_analysis`.

The analysis package depends on portable filesystem observation
contracts. It does not depend on scope composition, tree shaking,
traversal, scanning, persistence, the SDK or frontend applications.

An analyzer owns its configuration, analytical behavior,
intermediate execution state and artifact creation.

Analyzer instances belong to a single analytical execution.
They SHALL NOT be shared between independent executions.

Analyzers may consume observations synchronously or
asynchronously.

`AnalyzerOrchestrator` accepts explicitly composed analyzer
instances, delegates observation consumption, respects
asynchronous completion and delegates finalization.

The orchestrator SHALL NOT implement analyzer-specific
algorithms or application-specific execution behavior.

Observation consumption is initially sequential.

Finalization is terminal. Analytical execution failures
propagate and SHALL NOT produce a successfully finalized report.

### 3.5 Analytical artifacts

An analytical artifact is the immutable finalized outcome of
an individual analyzer.

Artifacts describe the analytical interpretation of supplied
observations.

Each analyzer determines whether the supplied successful observations
contained sufficient information to answer its analytical question.
Its artifact exposes that outcome.

Analytical completeness is distinct from traversal coverage.

### 3.6 Analysis reports

An analysis report is the collective immutable outcome of
the composed analyzers.

A report may contain multiple artifacts of the same type,
including artifacts produced using different analytical
configurations.

Collective analytical completeness is derived from the
constituent artifacts.

An analysis report SHALL NOT own scan identities, workflow
identities, scopes, traversal policies, observation intervals
or persistence information.

These responsibilities belong to the composite scanning
application feature consuming the report.

Scanning combines traversal coverage and analytical
completeness when presenting the outcome of an examination.

### 3.7 Frontend presentation

Frontends own the presentation of scan progress, analytical
artifacts and reports.

Formatting, unit conversion for display, terminal layout and
graphical presentation belong to the frontend.

Frontends SHALL NOT independently implement analytical ranking,
scan lifecycle transitions or authoritative coverage decisions.

## 4. Scan Identity and Workflow Independence

A scan has an identity independent of workflow identity.

A scan is bound to:

- A unique scan identifier.
- A trusted operating-system user.
- An authoritative target identifier.
- An immutable requested base scope and selection declarations.
- An immutable effective traversal scope.
- A verified base filesystem identity.
- An immutable traversal policy.
- Its requested analytical operations.

Standalone scanning SHALL NOT require an active workflow.

Starting or completing a standalone scan SHALL NOT create,
terminate or modify a workflow.

Standalone scan operations SHALL NOT increment workflow stream
versions.

A workflow may subsequently reference analytical operations and
artifacts through explicitly authorized workflow behavior.

Workflow association is deferred until Epic 9.

The single-unfinished-workflow invariant remains unchanged.

## 5. Scan Lifecycle

The scan lifecycle SHALL distinguish:

- Accepted.
- Running.
- Cancelling.
- Cancelled.
- Completed.
- Failed.
- Interrupted.

Exact state representations and transition contracts shall be
established during implementation.

A completed scan has durably committed scan execution information,
traversal coverage and finalized analytical artifacts.

Traversal coverage and analytical completeness are independent of
execution lifecycle.

A completed scan may produce a partial report when non-fatal
inspection issues prevent complete coverage.

A failed, cancelled or interrupted scan SHALL NOT be presented
as successfully completed.

### 5.1 Ownership

An accepted scan belongs to the authenticated operating-system
user and authoritative host.

A scan does not belong to an individual frontend process or
communication session.

Frontend disconnection SHALL NOT implicitly cancel an accepted
scan.

Authorized frontends may observe and request cancellation of an
existing scan belonging to their user.

Reconnection SHALL NOT implicitly repeat scan admission.

### 5.2 Concurrency

The initial implementation permits at most one active scan per
operating-system user, including single-file scans.

Competing scan admission SHALL be rejected through a typed
application outcome.

Ordinary directory inspection and workflow operations remain
independent of this constraint.

Separate authorized hosts may perform scans for different
operating-system users.

Scan scheduling, prioritization and queued execution are deferred.

### 5.3 Cancellation

Cancellation SHALL be cooperative and explicitly requested.

Cancellation must stop further traversal and release all owned
traversal and analytical resources.

A scan SHALL NOT report successful cancellation before its
execution resources have been released.

The active scan admission slot remains occupied until execution
resource disposal is confirmed.

Cancellation and successful completion SHALL be coordinated so
that a scan cannot acquire conflicting terminal outcomes.

The initial implementation does not finalize analysis reports
for cancelled scans.

### 5.4 Host termination and recovery

Orderly host shutdown SHALL stop accepting new scan operations
and dispose of active scan execution resources.

Unexpected host termination may leave a durable non-terminal
scan record.

A subsequent authoritative host SHALL reconcile such records
within its trusted ownership scope as interrupted.

Interrupted scans SHALL NOT automatically resume or restart.

Resumable traversal is deferred.

## 6. Traversal Scope and Policies

### 6.1 Scope resolution and incremental traversal

The requested scope consists of a base path and selection intent.
A standalone scan without selection declarations includes the
entire base scope. An explicitly empty selection SHALL NOT be
interpreted as a request to scan the entire base scope.

Selecting a directory recursively includes its descendants unless
an explicit exclusion applies. Selecting a regular file includes
that entry only. Unspecified descendants inherit the applicable
ancestor selection. Branches outside the effective selection
remain untouched.

Selecting a descendant of an excluded directory re-includes only
that descendant's scope. Its ancestors become partially selected
without implicitly including unrelated siblings or newly discovered
entries outside the selected descendant. For example, excluding
`/workspace/projects` and then selecting
`/workspace/projects/frontend/app` includes only the latter branch
within `projects`.

Scope resolution SHALL tree shake redundant selection declarations
into an immutable, sparse effective traversal scope. This operation
is pure, deterministic, idempotent and semantics-preserving. It
operates on target-native path ancestry, not on a materialized
filesystem tree, and SHALL NOT perform filesystem I/O.

For example, selecting `/workspace/projects` and its `frontend`
and `backend` descendants, and `/workspace/downloads`, while
excluding `/workspace/projects/node_modules` and
`/workspace/downloads/personal`, reduces to the two parent
inclusions and the two explicit exclusions.

The initial scanner SHALL use incremental depth-first traversal
guided by the effective scope. It SHALL NOT recursively enumerate
the entire base and discard unwanted observations afterwards.
Known selected roots may be established safely without enumerating
unrelated siblings. An ignored entry SHALL NOT be inspected,
opened for enumeration or recursively visited merely to discard it.
An ancestor needed to reach a re-included descendant may be opened
and verified for that purpose without enumerating its siblings.

Scope and traversal rules SHALL be evaluated before descent and
before unnecessary inspection wherever possible. Rules requiring
metadata are evaluated after obtaining the required facts.
Observation filtering does not determine directory descent.
Mandatory native safety checks cannot be bypassed by policy
composition.

Traversal resource usage SHALL be bounded by explicit resource
management policies.

Directory enumeration, observation consumption and cancellation
must cooperate without unbounded buffering.

Resource-budget exhaustion SHALL be reported explicitly and
must not silently omit intended scan coverage.

Scanning terminology is visit, descend, ignore and inspect.
Tree shaking removes redundant declarations, not filesystem
entries. Epic 8D lets users explicitly select individual observations for
the independent pruning capability defined in
[ADR 0006](0006-event-sourced-workflow-architecture.md#116-direct-regular-file-pruning).

### 6.2 Root establishment

The host SHALL validate the requested base and selected roots using
target-native path semantics.

The initial standalone scan accepts an absolute directory or
regular-file path. A directory is traversed recursively within
its effective scope; a regular file is inspected directly and
produces at most one largest-file candidate.

A symbolic link supplied as the final standalone base entry SHALL
be rejected. Selected descendant links may be observed without
following their destinations.

Root establishment must explicitly account for symbolic links
within ancestor components, path normalization and concurrent
filesystem changes. Selected descendants must be established
safely relative to the verified base without following discovered
symbolic links or crossing the established filesystem boundary.

The requested path and established traversal root SHALL remain
distinguishable where native resolution requires it.

Textual path-prefix checks alone do not establish containment.

### 6.3 Symbolic links

Recursive traversal SHALL NOT follow discovered symbolic links.

Symbolic links SHALL NOT expand the established scan scope.
A discovered link may be observed as an entry in its own right;
its destination is not implicitly inspected or traversed.
Broken symbolic links are subject to the same no-follow policy.

The native inspection boundary must account for directory
replacement and symbolic-link substitution during traversal.

No-follow behavior for only the final pathname component is
insufficient to establish recursive traversal safety.

Detected identity or boundary uncertainty SHALL prevent further
traversal of the affected branch.

Native implementations SHALL document their containment
guarantees and limitations under concurrent filesystem changes.

### 6.4 Filesystem boundaries

The initial scanner SHALL remain within the established base
filesystem identity, including when resolving selected descendants.

Entries belonging to a different filesystem identity SHALL be
excluded from traversal and analysis.

The effective filesystem-boundary policy SHALL be retained in
the scan-specific execution information, outside `AnalysisReport`.

Unavailable identity information SHALL NOT be interpreted as
proof that a boundary has been satisfied.

The initial policy does not claim to identify every possible
mount alias or filesystem-specific namespace arrangement.

Cross-filesystem scanning is deferred.

### 6.5 Entry inclusion

Regular files are eligible for the initial largest-files analysis.

Directories are traversal containers.

Hidden entries and application bundles receive no special
exclusion solely because of their naming or presentation.

Symbolic links, sockets, devices and other non-regular entries
may be observed but are not eligible largest-file candidates.
Traversal does not follow links or descend into non-directories.
Analytical eligibility does not determine cleanup potential.

### 6.6 Coverage and inspection issues

Coverage is measured against the effective scope and traversal
policy, not all entries under the requested base path.

Expected selection and policy exclusions SHALL be distinguishable
from unexpected inspection failures. An intentionally ignored
branch does not by itself make scan coverage partial.

Non-fatal descendant inspection failures SHALL permit traversal
of unaffected branches.

Such failures SHALL reduce the reported coverage of the scan.

An invalid or inaccessible root prevents successful scanning.

Inspection issue collection SHALL remain bounded while
preserving aggregate counts and representative diagnostics.

A scan with complete coverage is not an atomic filesystem
snapshot.

Observations describe filesystem state encountered during the
recorded observation interval.

## 7. Largest-Files Analysis

The initial analyzer ranks regular file entries by logical file size.
Its candidate limit SHALL be positive and configurable, defaulting to ten.
The analyzer SHALL NOT perform additional filesystem inspection or I/O.

Allocated file size SHALL be retained when available.

An unavailable logical file size excludes the affected file from ranking
and reduces analytical completeness. Inspection failure observations
belong to traversal coverage. Unavailable allocated size or identity does
not independently reduce logical-size ranking completeness.

The analyzer SHALL retain at most k candidates in a bounded min-heap,
using O(k) candidate storage and O(n log(k + 1)) worst-case ranking work
for n eligible observations.

Equal logical sizes SHALL be resolved by ascending exact path spelling.
Repeated observations with equal logical size and path use optional
metadata as deterministic secondary tie-breakers.

The initial analysis ranks directory entries by path.

Different hard-linked paths may independently appear in the
result.

Filesystem identity SHALL be retained when available.

Logical and allocated size SHALL NOT be represented as a
guarantee of reclaimable storage.

Physical storage accounting, clone detection and global
hard-link deduplication are deferred.

## 8. Persistence

Durable scan identity, lifecycle information, finalized artifacts
and report coverage information SHALL be persisted independently
of the workflow event journal.

Individual filesystem observations, intermediate analyzer
state and high-frequency progress snapshots SHALL NOT be
persisted in the workflow event journal.

The initial implementation does not persist the complete
filesystem observation stream.

### 8.1 Persistence ownership

The SDK defines scan and artifact persistence contracts.

Persistence adapters implement durable storage and transactional
consistency.

The existing host-owned SQLite persistence context SHALL be
extended rather than introducing an independently managed
scanning database connection.

All scan and report operations SHALL remain scoped to trusted
operating-system ownership.

### 8.2 Admission and completion

Scan admission SHALL be idempotent within its trusted ownership
scope.

Repeated equivalent requests using the same admission identity
SHALL NOT create additional scans.

Conflicting reuse of an admission identity SHALL be rejected.

Successful scan completion SHALL atomically commit:

- Terminal scan lifecycle.
- Final execution and coverage information.
- Finalized analytical artifacts.

Successful completion SHALL NOT be published before its durable
representation has been committed.

A persistence failure SHALL NOT be represented as successful
completion.

### 8.3 Historical artifacts

Finalized artifacts describe historical filesystem observations.

A later scan produces independently identified results.

Previously finalized artifacts SHALL NOT be silently replaced
with observations from a later scan.

Artifact retention and explicit report removal policies are
deferred.

### 8.4 Persistence trust boundary

The machine-wide persistence trust model established by
ADR 0008 remains applicable.

Reports may contain sensitive filesystem paths and metadata.

Owner-scoped SDK operations do not provide confidentiality
against an authorized operating-system user directly accessing
the shared SQLite database.

The initial implementation SHALL document this limitation.

Stronger per-user persistence confidentiality requires a
separate architectural decision.

## 9. Execution Telemetry and Presentation

The connected SDK SHALL expose reactive execution telemetry through
`RudraSdk.observe_state()`. An owner-scoped telemetry capability will
contribute immutable state to the authoritative `RudraState` alongside
workflow state. Connected integration will contribute a typed telemetry
key, an authoritative source and its codec at host composition. The SDK
will register the matching codec and consumers will select the typed slice.
Composite state read and delivery retain their authenticated session and
revision contracts.

The execution-local telemetry capability owns measurement and immutable
snapshot production. The examination owner establishes terminal outcomes
after relevant finalization and resource disposal. Telemetry consumes each
existing `FilesystemObservation` independently of analysis. It counts
successful entry observations, inspection issues and regular-file logical
sizes, not unique objects, fully enumerated directories or physical
storage. The owning domain supplies established empty state and retains a
terminal execution until explicit retirement. A terminal execution does
not terminate domain observation. The host can publish those snapshots
without consulting workflow persistence. Frontends control their
rendering cadence independently.

Measurement accumulation, monotonic snapshot sampling and publication
scheduling have separate implementation responsibilities. The telemetry source
owns and retains execution capabilities and delegates authoritative latest-value
observation to reusable SDK infrastructure. Publication failure invalidates
observation without fabricating a terminal execution outcome. The borrowed
execution capability has no knowledge of the source's private implementation.

Inspection diagnostics SHALL have independent execution-local accumulation,
validation, serialization and authoritative state. Telemetry counts failed
observations but does not retain detailed diagnostic records. Diagnostics
retain exact counts per distinct error category, failed operation and native
path spelling. Repeated occurrences increment existing aggregates, preserving
the first observed message. Pure hierarchical grouping uses target path
semantics and the requested base, without filesystem access. Grouping accepts
an explicit nonnegative path-row budget, preserves exact paths when they fit,
and greedily refines disjoint prefix subtrees otherwise. Each distinct record
contributes location utility `1 / (1 + distance)` for the number of hidden
path components. Ties prefer represented distinct records, then exact
locations and occurrence counts; candidate ordering is deterministic. This
heuristic does not guarantee a globally optimal summary. The requested base
SHALL NOT be a derived aggregate. Direct and descendant occurrence counts
remain separate; omitted records remain retained in the diagnostic snapshot.
A displayed ancestor with descendant failures is not proof of an access
denial at that ancestor.

Snapshot invariants are enforced by an immutable registry of feature-owned
validators. Independent validation issues are aggregated before rejection;
mandatory construction cannot bypass the registry. Strict wire decoding
continues to reject malformed snapshots. Validation diagnostics do not imply
that a failure is user-correctable.

State publication SHALL be bounded and coalescible. For the local diagnostic
experiment, pending latest-value delivery is bounded while diagnostic content
may grow with distinct failed path/operation/category identities. Production
host integration SHALL establish diagnostic storage and transport budgets
before exposing unrestricted diagnostic payloads over the connected protocol.

When total work is unknown, presentation SHALL report activity and
observed measurements. A preliminary traversal solely to manufacture a
completion percentage is outside this design.

Epic 8C will implement the portable execution-local capability and
demonstrate it in the largest-files development playground. The playground
can coordinate a local typed projection from the sources it owns.
Production composition of telemetry and its codec is a later integration.

Slow or disconnected observers SHALL NOT introduce unbounded
memory consumption or prevent scan execution from progressing.

A newly attached observer SHALL be able to obtain current scan
state without having received previous telemetry snapshots.

Terminal outcomes SHALL remain discoverable independently
of intermediate telemetry delivery. Source lifecycle and execution
lifecycle are independent. Completion, cancellation and execution failure
are values in a healthy telemetry source until its owner retires them.

Scan observation SHALL NOT require replaying workflow events.

The scan implementation SHALL preserve host responsiveness
during filesystem traversal and analysis.

Execution isolation may be introduced where required to
prevent native inspection from blocking host communication.

## 10. Extension Boundaries

The initial scanner SHALL support explicitly composed traversal
policies and analytical consumers. Composition is preferred where
it serves concrete responsibilities; no particular design pattern
or general-purpose extension framework is prescribed.

Only extension contracts required by actual scanning and
analysis responsibilities SHALL be introduced.

Intelligent analysis, contextual enrichment, automated candidate
marking and plugin architecture are deferred. Their contracts and
interaction with scanning will be decided in a future epic.
Dynamic plugin discovery, loading, dependency resolution and
general-purpose analysis middleware are outside Epic 8.

Scope composition, tree shaking, traversal and analysis are independent
foundational packages. Scanning is a composite SDK application feature.
The SDK exposes these public contracts without redundant capability
wrappers. Further package boundaries require concrete responsibility
or reuse requirements.

## 11. Alternatives Considered

### Treating every scan as a workflow

Rejected because standalone read-only analysis does not
represent a complete inspection and cleanup trajectory.

### Performing analysis in frontends

Rejected because it duplicates application behavior and
requires transferring potentially millions of observations
across the communication boundary.

### Traversing separately for each analyzer

Rejected because it repeats filesystem inspection and can
produce inconsistent analytical observation intervals.

### Persisting every observation as a workflow event

Rejected because transient inspection data does not represent
durable workflow decisions and would unnecessarily expand
workflow history and replay costs.

### Introducing a generalized plugin framework

Deferred until concrete analytical requirements establish
the necessary extension boundaries.

## 12. Consequences

### Benefits

- Independent standalone analysis.
- Reusable filesystem traversal.
- Multiple analytical consumers of one observation stream.
- Bounded initial analyzer memory.
- Portable immutable analytical artifacts.
- Authoritative connected execution.
- Reactive progress without workflow journal growth.
- Independent frontend presentation.

### Costs

- Explicit scan lifecycle and resource ownership.
- Additional native traversal boundary guarantees.
- Separate scan and artifact persistence responsibilities.
- Cancellation and host recovery coordination.
- Bounded progress publication and issue aggregation.
- Verification of host responsiveness during scanning.

## 13. Implementation Status

Accepted architectural direction.

Epic 8A and 8B are completed and locally verified. Subsequent
implementation is governed by:

[Epic 8 — Filesystem Scanning and Analysis](../epics/rudra-epic-8-filesystem-scanning-and-analysis.md).

Explorer integration, workflow cleanup planning and additional execution tracks
remain outside Epic 8.

### Epic 8D delivery boundary

The connected product scan admits a session-owned execution, provides latest
telemetry and bounded diagnostic snapshots, and retains its final report until
session retirement or replacement. Durable scan and artifact persistence,
reconnection and independent reactive observation remain in the Epic 8
roadmap. Scan observations remain outside workflow history. Direct pruning
uses its own durable authorization and outcome journal.
