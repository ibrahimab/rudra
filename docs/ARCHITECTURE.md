
# Rudra — Software Architecture

Version: 1.8
Last updated: 2026-12-25
**Status:** Architectural baseline

## 1. Purpose

Rudra is a cross-platform, safety-first filesystem inspection and cleanup application.

Its primary purpose is to help users understand filesystem storage consumption, explore directories interactively, identify cleanup candidates, and make informed decisions about removing unnecessary data.

Rudra is not an autonomous disk cleaner.

The user remains the authority over what is selected, reviewed, approved, and ultimately removed.

The initial implementation targets macOS and provides a command-line interface with an interactive terminal wizard.

The architecture must support future Windows and Linux adapters, graphical applications built with Flutter, and reusable functionality through a pure-Dart SDK.

## 2. Foundational Principles

The following principles are architectural invariants.

### 2.1 User authority

Rudra must never autonomously decide to remove filesystem content.

Every cleanup candidate is explicitly selected by the user.

Every cleanup execution requires explicit approval of the complete cleanup plan.

The following actions never authorize filesystem deletion:

- Inspecting a file or directory.
- Navigating through the wizard.
- Marking an item for cleanup.
- Saving or pausing a session.
- Resuming a session.
- Cancelling a session.
- Generating a cleanup preview.

Marking an item expresses intent, not authorization to execute.

### 2.2 Read-only exploration

The entire interactive inspection wizard is a dry-run collection process.

During exploration, Rudra may:

- Inspect filesystem entries.
- Enumerate directory contents.
- Collect available metadata.
- Calculate or estimate storage consumption.
- Identify potentially unnecessary files.
- Explain risks associated with cleanup candidates.
- Record the user's cleanup selections.
- Persist wizard progress and inspection observations.

The wizard must not modify, move, truncate, or delete filesystem content.

Writing session state to Rudra's own persistence database is permitted and does not constitute cleanup of the inspected target.

### 2.3 Explicit execution boundary

Cleanup execution is architecturally separate from exploration and planning.

No filesystem mutation may occur until:

1. The user has completed the desired exploration.
2. A complete cleanup plan has been assembled.
3. Every candidate has been validated.
4. The complete plan has been presented for review.
5. The user has explicitly confirmed execution.

Rudra must never perform unattended, scheduled, inferred, or background cleanup.

Execution is limited to the explicitly approved plan.

### 2.4 Filesystem state verification

Filesystem state may change between inspection, selection, approval, and execution.

Rudra must not assume that a previously inspected path still references the same filesystem object.

Each cleanup candidate must be revalidated before execution.

If relevant filesystem state has changed, or cannot be reliably verified, the cleanup execution must be blocked.

The user must inspect the affected candidate again and explicitly approve the updated cleanup plan.

### 2.5 Fail-closed behavior

Uncertainty must not be interpreted as safety.

Missing metadata, inaccessible entries, changed identities, incomplete directory scans, unsupported safeguards, and unexpected errors must prevent unsafe cleanup.

Rudra must never silently skip validation or treat an incomplete scan as complete.

### 2.6 Platform independence

The core SDK must remain independent of:

- Command-line presentation.
- Terminal UI frameworks.
- Flutter widgets.
- Platform-specific filesystem implementations.
- SQLite implementation details.

Operating-system differences are isolated behind explicit contracts and adapters.

### 2.7 Auditable decisions

User decisions, relevant inspection observations, cleanup-plan changes, confirmations, and execution outcomes must be persistable as auditable events.

Rudra must distinguish between:

- What was discovered.
- What the user selected.
- What the user approved.
- What Rudra attempted.
- What actually happened.

These are different facts and must not be conflated.

## 3. Technology Stack

Rudra uses a Dart Pub Workspaces monorepo.

### 3.1 Core technologies

- Dart 3.6 or newer, subject to the workspace SDK constraint.
- Dart Pub Workspaces.
- Pure-Dart domain and SDK packages.
- A modular command-line application.
- Platform-specific filesystem adapters.
- SQLite for persistent sessions and audit records.
- `package:test` for automated testing.
- Flutter for future graphical applications.

### 3.2 Terminal interface

The initial product is CLI-first.

An interactive terminal wizard will provide directory exploration, inspection results, cleanup marking, review, and session navigation.

Nocterm is a leading candidate for the terminal UI framework, but its adoption is subject to prototype validation.

The SDK must not depend on Nocterm or another presentation framework.

### 3.3 Future graphical interfaces

Flutter applications must reuse the same SDK, inspection contracts, session orchestration, cleanup plans, and safety policies.

A graphical interface must not implement separate cleanup business rules.

All application interfaces must use the same domain-level approval and execution mechanisms.

## 4. Repository Structure

The repository is rooted at:

`~/projects/rudra`

The established package organization is:

    rudra/
      rudra
      pubspec.yaml

      apps/
        cli/
          bin/
            rudra.dart

      packages/
        sdk/
        scope/
        tree_shaking/
        traversal/
        analysis/
        events/
        validation/
        telemetry/
        diagnostics/
        progress/
        communication/
        host/
          lib/src/
            composition/macos/
            identity/macos/
            lifecycle/macos/
            ownership/macos/
            storage/macos/
        platform/
          macos/
        targets/
          contracts/
          inspection/lib/src/macos/
        persistence/
          sqlite/

      docs/
        ARCHITECTURE.md
        DEVELOPMENT.md
        decisions/

This describes the established architectural layout, not an exhaustive inventory of every implementation file.

### 4.1 rudra_cli

Responsible for:

- Production command registration.
- Development command registration.
- Command-line argument handling.
- Interactive wizard presentation.
- User input and confirmation.
- Presentation of inspection results.
- Translating application outcomes into process exit codes.

The CLI must not contain filesystem inspection algorithms, persistence rules, or cleanup safety policy.

The CLI is a consumer of the SDK.

The CLI uses a feature-first organization, governed by ADR 0005.

The CLI source structure includes:

apps/cli/lib/
  rudra_cli.dart
  rudra_cli_composition.dart
  src/
    rudra_cli.dart
    composition/
      cli_composition.dart
      product_sdk_composition.dart
    core/
      cli/
        cli_build_profile.dart
        command_contribution.dart
        rudra_cli_module.dart
        rudra_exit_code.dart
      rendering/
        renderer.dart
        theme.dart
        helpers/
          byte_size_formatter.dart
          terminal_geometry.dart
          terminal_text.dart
        bare/
          bare_widget_renderer.dart
          inline_terminal_region.dart
          helpers/
            ansi_control.dart
            ansi_sgr.dart
            ansi_text.dart
            terminal_output.dart
        widgets/
          terminal_column.dart
          terminal_label.dart
          terminal_widget.dart
    features/
      acceptance/
        application/
        cli/
        native/
      dev_tools/
        application/
        cli/
      playground/
        cli/
      about/
        cli/
          about_cli_module.dart
          about_command.dart
        presentation/
          about_presenter.dart
          about_view_model.dart
          bare_about_renderer.dart
          widgets/
            about_screen.dart
            information/
              about_information.dart
              about_information_view_model.dart
      explorer/
        application/
          explorer_action_registry.dart
          explorer_controller.dart
          explorer_model.dart
          explorer_runner.dart
        cli/
          explore_command.dart
          explorer_cli_composition.dart
          explorer_cli_module.dart
        terminal/
          dart_explorer_terminal_host.dart
          explorer_terminal_device.dart
          explorer_terminal_host.dart
          terminal_input.dart
        presentation/
          bare_explorer_renderer.dart
          explorer_view_model.dart
          widgets/
            explorer_screen.dart
            header/
              explorer_header.dart
              explorer_header_view_model.dart
            actions/
              explorer_actions.dart
              explorer_actions_view_model.dart
            directory/
              explorer_directory.dart
              explorer_directory_view_model.dart
            footer/
              explorer_footer.dart
              explorer_footer_view_model.dart
      filesystem/
        cli/
          filesystem_cli_module.dart
          list_command.dart
        presentation/
          bare_filesystem_renderer.dart
          directory_listing_presenter.dart
          filesystem_view_model.dart
          widgets/
            directory_listing/
              directory_listing_view_model.dart
              directory_listing_widget.dart
            directory_inspection_issues/
              directory_inspection_issues_view_model.dart
              directory_inspection_issues_widget.dart
      welcome/
        application/
          welcome_controller.dart
          welcome_model.dart
        presentation/
          bare_welcome_renderer.dart
          welcome_presenter.dart
          welcome_view_model.dart
          widgets/
            welcome_screen.dart
            header/
              welcome_header.dart
              welcome_header_view_model.dart
            target/
              welcome_target.dart
              welcome_target_view_model.dart
            commands/
              welcome_commands.dart
              welcome_commands_view_model.dart
            footer/
              welcome_footer.dart
              welcome_footer_view_model.dart
      workflow/
        cli/
          workflow_cli_module.dart
        explorer/
          workflow_explorer_contribution.dart
          workflow_start_explorer_action.dart
          workflow_stop_explorer_action.dart

Feature directories own their presentation and command implementations.

Core contains only reusable CLI infrastructure.

Application composition creates concrete dependencies and supplies
them to features.

The test directory mirrors feature and core ownership. Composition tests
exercise the runtime entrypoint and integration tests cover cross-feature calls.

### 4.2 rudra_sdk

Responsible for:

- Inspection orchestration.
- Directory traversal.
- Storage aggregation.
- Scan boundaries.
- Session lifecycle rules.
- Wizard domain state.
- Cleanup candidate selection.
- Cleanup-plan construction.
- Conflict detection and resolution.
- Cleanup validation policy.
- Execution authorization policy.
- Coordination of explicit cleanup execution.

The SDK owns application behavior, not operating-system-specific filesystem operations.

### 4.3 rudra_target_contracts

Responsible for platform-independent filesystem inspection types and interfaces.

Current contracts include:

- `TargetPath`
- `FilesystemEntry`
- `FilesystemEntryKind`
- `FilesystemMetadata`
- `FilesystemPermissions`
- `FilesystemIdentity`
- `TargetCapabilities`
- `TargetCapabilityStatus`
- `TargetInspectionFeature`
- `TargetInspectionErrorCode`
- `TargetInspectionOperation`
- `TargetInspectionException`
- `TargetInspector`

The contracts package must remain independent of the CLI, SDK implementation, Flutter, and platform-specific adapters.

### 4.4 rudra_target_inspection

Implements read-only filesystem inspection against portable target
contracts. The macOS adapter lives under its inspection capability.

The macOS adapter is responsible for translating native filesystem observations and errors into Rudra's platform-independent models.

It must not decide what the user should delete.

### 4.5 rudra_persistence_sqlite

Provides SQLite-backed persistence for domain state.

Its responsibilities will include:

- Session records.
- Wizard checkpoints.
- Cleanup selections.
- Inspection snapshots.
- Cleanup-plan revisions.
- User decisions.
- Validation results.
- Execution journals.
- Audit events.

SQLite must not become the owner of domain policy.

The SDK defines the rules; the persistence adapter stores and retrieves their state.

### 4.6 Authenticated host execution

The production CLI and future graphical clients use `RudraSdk` to connect to
one authoritative host for their effective operating-system user. The connected
host supplies its configured filesystem target for directory inspections and
workflow establishment. Inspection admission returns the target identifier so
listings preserve its provenance. Workflow Start binds the host target before
durable submission. Workflow identities, command history and deterministic
replay retain the target. Client OS, connectivity and the host target are
independent.

`RudraHost` owns portable application execution, state publication and its
Communication lifecycle. The transport registry catalogs inactive factories.
The host supplies immutable `TransportConfiguration` policy, and Communication
resolves the configured entries, binds them before session admission and owns
their disposal. The default policy enables only the native local transport.
Explicit client endpoints use `ConnectionParams`. A socket override changes
the listening location while retaining effective-UID authentication and host
ownership.

`apps/cli` provides the executable and delegates host startup to `rudra_host`.
That package selects native composition and supplies trusted identity, ownership,
storage, shutdown and inspection to the shared SDK runtime. It depends on the
SDK, Communication, SQLite and target inspection. SQLite and the SDK use
portable contracts. Communication has no dependency on application semantics.
The host, Communication and the inspection adapter share Darwin metadata
primitives. The host and Communication also share effective identity and the
per-user runtime location. Each capability owns its resource policy.

All production hosts open separate connections to the same database. Each host
scopes submissions and journal restoration to its trusted user and publishes
commits within its own context. The SQLite adapter owns schema and transaction
coordination.

[ADR 0008](decisions/0008-machine-wide-persistence-and-transport-independent-connectivity.md) records the architecture. [Host provisioning and usage](DEVELOPMENT.md#running-the-macos-host) describes the native paths and operating requirements.

Optional filesystem access setup belongs to the interactive frontend and
the local platform adapter. On macOS, the CLI records that onboarding was
offered to the current user, and the platform adapter opens System Settings
only in response to an explicit action. macOS owns the grant for the installed
signed application. Explicit managed startup uses Launch Services to open
that app in the user's graphical session, so privacy attribution follows
the installed app independently of the frontend. The optional bundled
login agent starts the same managed host under the app's identity.
Background startup ignores the onboarding preference.
Connected inspection uses the host's effective access and reports typed
denials and incomplete coverage through existing SDK results. A filesystem
access grant leaves pruning authorization and native removal safeguards
under the execution gatekeeper.

#### Composite SDK application state

`RudraState` is the authoritative immutable application snapshot consumed
through `RudraSdk.observe_state()`. Each domain owns an immutable `StateSlice`,
a namespaced `StateSliceKey<T>` and a typed codec. The snapshot retains
immutable bindings by reference and validates exact types and coverage against
the explicitly required keys. A typed selector returns null for an absent
slice. A domain can independently represent established emptiness inside its
own slice value.

`RudraHost` pairs each owner-scoped source with its codec in a
`StateSliceSource<T>`. The same contributions define the required slice set
for snapshot construction and wire serialization. The SDK independently
registers the matching feature codecs. The workflow feature owns
`WorkflowsState`, its codec and its `state.workflows` selector, along with
restoration, commit reconciliation and verified absence of an unfinished
workflow. Workflow snapshot slices remain nested inside this application
slice and retain their event-sourced semantics.

The coordinator subscribes to every required input before producing a
composite. The first snapshot uses the latest value available from each input
when all inputs are ready. Each subsequent accepted update replaces only
its own domain value. A coherent composite is the set of latest accepted,
independently validated values at one step in source callback order. The
values can refer to different points in time, and their assembly carries
no cross-domain transactional guarantee.

Every source owns initial restoration and the ordering of its snapshots.
The workflow observer watches commits before starting replay, serializes
reads and retries any result overtaken by an observed commit. Between
accepting a new commit hint and finishing reconciliation, other domains can
publish using the last accepted workflow value. Their changes do not
replay workflow history. Explicit SDK reads revalidate workflow evidence on
the same lane and return the latest composite after reconciliation. An
explicit revalidation of the same immutable workflow version or the same
verified absence retains the prior workflow value without a new revision.
Out-of-process changes are discovered on a fresh read or restoration.

`StatePublication` owns the coordination subscription. It assigns a
generation and revision independent of domain counters and retains the
latest composite. Each subscriber admits one delivery and retains one
replaceable pending publication, with capacity covering active and draining
subscriptions. A required source error or unexpected completion invalidates
the generation and terminates host observation. Host shutdown cancels the
coordination subscription and drains input cancellation before persistence
is released. An ended execution can be represented as a domain value while
its owner-level source remains open.

Both State Read and State Delivery use the same `RudraStateCodec` composition.
It emits fields in stable wire order and rejects missing and unknown fields.
The workflow slice retains the existing `workflows` wire field. Host and SDK
must agree on additional required fields. Authenticated session ownership
applies before read or subscription admission. The connected SDK validates publication
ordering, maintains bounded local delivery and establishes a fresh
observation after reconnection.

### 4.7 rudra_scope

Provides immutable filesystem selection contracts and
selection composition.

The scope package owns:

- Requested filesystem scopes.
- Explicit inclusion and exclusion declarations.
- Selection composition.
- Effective filesystem scope representation.
- Distinction between entire-base and explicit empty selection.

Scope composition performs no filesystem I/O.

The package depends on portable target contracts for
target-native lexical path semantics.

### 4.8 rudra_tree_shaking

Provides pure filesystem selection resolution.

The tree-shaking package resolves inherited selection and
reduces redundant declarations into an immutable sparse
effective scope.

It operates exclusively on declared filesystem paths and
their lexical ancestry.

It does not inspect filesystem entries or construct an
inventory of actual filesystem contents.

The package depends on scope and portable target contracts.

### 4.9 rudra_traversal

Provides incremental scope-guided filesystem traversal.

The traversal package owns:

- Depth-first traversal orchestration.
- Effective selection evaluation.
- Filesystem boundary policy.
- Entry observation and descent policy.
- Directory resource budgeting.
- Cooperative cancellation.
- Typed exclusions and coverage accounting.
- Execution-local resource coordination and disposal.

Traversal consumes an effective filesystem scope and a
portable native traversal capability.

It does not depend on tree-shaking implementation, scanning
jobs, workflows, analytical operations or frontend state.

Native filesystem access remains behind portable target
contracts.

### 4.10 rudra_analysis

Provides independent, observation-driven filesystem analysis.

The analysis package owns analyzer contracts, explicit orchestration,
concrete analytical algorithms and immutable artifacts and reports.
Analyzers own operation-local configuration and state. The orchestrator
sequentially delegates synchronous or asynchronous consumption and
terminal finalization without implementing individual algorithms.

Analytical completeness measures the sufficiency of successfully
observed information for an analytical question, not traversal coverage.

The package depends on portable filesystem contracts and the required
collection and report APIs of `rudra_telemetry`. The SDK exports its public API.
Live analysis receives existing immutable observations through an ordered,
failure-propagating collection. Retrospective analysis uses `FilesystemDataset`
with a fresh composition per pass. The dataset rejects reported collection loss.
Scope, traversal and persistence remain independently owned.

### 4.11 Filesystem capability composition

The SDK exposes filesystem scope composition, tree shaking
and traversal through `FilesystemCapabilities`.

The configured target supplies lexical path semantics and
verified native traversal access.

Consumers interact with these capabilities without constructing
their intrinsic execution dependencies.

Filesystem capability composition is intended for authoritative
application execution.

It does not establish an independent frontend filesystem
execution path or replace the authenticated host connection.

Scanning is a composite SDK application feature consuming scope
composition, tree shaking, traversal and analysis. Analysis is not
a target-bound wrapper within `FilesystemCapabilities`.

### 4.12 Publication and observation

`rudra_events` resolves stable exact-type channels before a producer loop.
Publication accepts immutable references into shared segments without calling
consumers. Independent subscriptions drain in later event-loop turns and
await their own asynchronous callbacks in order. A shared `EventSequence`
orders multiple registrations for one consumer. A slow reader can trail the
entire producer. Temporal independence from callback completion still leaves
CPU and memory contention on a shared isolate. Consumers can offload sendable
batches with `subscribe_batches` where parallel work justifies the cost.

Registry retirement stops admission. Accepted work survives until settlement
or explicit, counted discard. An owner can join a prefix or the final drain.
Process memory bounds pending delivery. There is no lag-based detachment.
A different events library supplies coalescing latest-value state and typed
slice identities. Historical report retention has its own budget. Durable
workflow evidence remains on the transactional path.

The SDK and host compose operation-local and owner-local observation scopes.
An opted-in remote scan also has a private session scope. The common
`rudra_validation` package keeps structured model validation available
independently of SDK composition.

| Owner | Inputs | Outputs |
| --- | --- | --- |
| `rudra_progress` | Execution lifecycle, entries, issues | Measured counters, elapsed time, latest path and sampled snapshots |
| `rudra_diagnostics` | Issues and separately configured debug subscriptions | Bounded location aggregates, omitted counts, diagnostic snapshots |
| `rudra_telemetry` | Declared typed inputs with current demand | Live records, passive bounded reports, optional explicit archives |
| `rudra_analysis` | Required ordered collection or retained records | Finalized analytical artifacts |

A passive reporter fixes local eligibility from creation through its first
close request. Asynchronous sealing joins that projection prefix. Application
completion has no dependency on the report. The connected SDK selects
wire types at scan admission. Authorized sessions receive a bounded terminal
batch only for requested scan evidence. A private collector waits for that scan's
derived samples and sealed report before transfer. The client can narrow
or release demand. A status read and a telemetry delivery are independent. Standard
progress display needs no raw entry transfer. Coverage and requested ranking
remain correct even if every optional observation is dropped.

See [ADR 0010](decisions/0010-typed-publication-and-observation.md),
[Epic 9 SDK examples](epics/rudra-epic-9-publication-and-observation.md)
and [benchmark evidence](observation-production-benchmarks.md).

## 5. CLI Architecture

Rudra uses a modular `RudraCli` framework.

Features describe their commands through `RudraCliModule` contributions.
Each contribution declares command names and aliases, a lazy command factory,
availability, and nested contributions. Product commands default to
`CommandAvailability.all`. `CommandAvailability.development` can apply to
an individual command or an entire branch.

### 5.1 Module responsibilities

Modules declare metadata without acquiring execution resources. The registry
filters the command tree before invoking factories. The filtered tree supplies
the `args` parser, generated help, aliases, and dispatch.

A contribution may declare a direct leaf as its default subcommand.
A bare command path selects that child only when both parent and child
are available. Explicit subcommands, options and help remain subject to
normal argument parsing.

### 5.2 Entrypoint and build profiles

`apps/cli/bin/rudra.dart` dispatches private host entrypoints before public
commands. Public commands share `compose_cli()`. The root `./rudra` launcher
sets Dart's compile-time `rudra.development` declaration to true. Production
uses the default false and installed executables have no runtime profile
selector. Development repository discovery and bundle preparation sit within
compile-time guards so the installed executable works independently of a
checkout and AOT can discard development execution code.

### 5.3 Exit codes

`RudraExitCode` provides typed process exit outcomes.

Exit codes belong to the CLI application boundary.

Domain and filesystem inspection errors must remain independent of CLI exit codes.

### 5.4 Development commands

The root `./rudra` development launcher supports:

- `./rudra format`
- `./rudra analyze`
- `./rudra test`
- `./rudra check`
- `./rudra verify all`
- `./rudra build`
- `./rudra flow list`
- `./rudra playground`
- `./rudra playground traversal`
- `./rudra playground largest-files /absolute/path`

`./rudra test` supports selective testing through the existing development command implementation.

`./rudra check` is the full repository verification command.

`./rudra build` verifies compiled help and dispatch against development
paths from contribution metadata, including aliases and nested commands.
The playground runs direct scope, tree-shaking, traversal and analysis
experiments with authoritative SDK capabilities in development. The bare
playground invocation retains the original traversal experiment as its
default subcommand.

### 5.5 CLI Presentation and Rendering Architecture

The CLI uses a lightweight, SDK-first presentation architecture.

Application behavior, presentation data preparation, and rendering
are separate responsibilities.

The established presentation flow is:

    CLI composition
         |
         v
    Controller / Command
         |
         v
    Public Rudra SDK
         |
         v
    Feature Presenter
         |
         v
    Immutable ViewModel
         |
         v
    Renderer<TViewModel>

Controllers and commands consume public SDK application services.

Presenters convert SDK observations and application state into
presentation-ready models.

ViewModels contain no filesystem services, native adapters,
terminal input, or renderer-specific escape sequences.

Renderers consume ViewModels and produce backend-specific output.

### 5.5.1 Rendering contract

The shared rendering contract is:

    Renderer<TViewModel>

It defines the operation:

    void render(TViewModel view_model);

Concrete implementations receive their dependencies through
application composition.

Controllers and commands must not instantiate concrete rendering
backends.

The initial backend is a bare terminal renderer.

Future backends may use Nocterm or another terminal UI framework.

Rendering backend selection is a CLI composition responsibility,
not an SDK responsibility.

### 5.5.2 Feature-specific presentation

CLI features own their presentation implementations.

A feature may contain commands, controllers, models, presenters,
view models, input handlers, and renderers depending on its needs.

A universal MVC hierarchy is not required.

The About feature uses the same composable terminal presentation
architecture as Explorer, Welcome, and Filesystem.

`AboutCommand` coordinates the request without performing output.
`AboutPresenter` prepares an immutable `AboutViewModel`, containing
the dedicated `AboutInformationViewModel`.

`AboutScreen` composes `AboutInformation` using `TerminalColumn`.
`BareAboutRenderer` delegates terminal encoding and styling to
the shared `BareWidgetRenderer`.

About has no application controller because it performs no
application workflow, filesystem inspection, or state mutation.

The product name and rendering backend are supplied by
the product composition through `AboutCliModule`.
The feature does not depend on SDK services or direct stdout access.

Welcome uses application and presentation responsibilities under its
feature directory.

`WelcomeController` coordinates one read-only SDK listing request.
`WelcomeModel` preserves validated application state.

`WelcomePresenter` converts that state into `WelcomeViewModel`,
which composes independently owned header, target, command, and
footer presentation models alongside an optional `FilesystemViewModel`.

`WelcomeScreen` composes its visual components with the shared
`TerminalColumn` infrastructure and reuses `DirectoryListingWidget`
for filesystem entries.

`BareWelcomeRenderer` delegates main output to
`BareWidgetRenderer` and independently renders typed inspection
diagnostics using `DirectoryInspectionIssuesWidget`.

Welcome does not construct or nest a filesystem-specific renderer,
duplicate filesystem metadata formatting, or perform inspection
operations during presentation.

The filesystem feature owns reusable presentation components for
directory listings and inspection diagnostics.

`DirectoryListingPresenter` converts one SDK directory observation
into a `FilesystemViewModel`, which composes two independent
presentation models:

- `DirectoryListingViewModel` contains observed entry rows and
  directory-listing layout information.
- `DirectoryInspectionIssuesViewModel` contains inspection
  completeness and typed diagnostic information.

`FilesystemViewModel` validates that both components agree on
inspection completeness.

`DirectoryListingWidget` and `DirectoryInspectionIssuesWidget`
render their respective component models without invoking SDK
services or performing filesystem operations.

The `BareFilesystemRenderer` delegates rendering to these widgets
through the shared terminal rendering backend.

Welcome and Explorer reuse filesystem presentation without
duplicating SDK inspection or metadata-formatting logic.

Feature dependencies remain directional: Welcome and Explorer may
depend on filesystem presentation, but filesystem presentation
must not depend on either consuming feature.

Explorer owns transient navigation state and input decoding under
`features/explorer/`.

Explorer uses the public SDK for filesystem observations.

The scan feature reuses Explorer's terminal host and input decoder for
result navigation, review and terminal restoration.

The CLI does not implement native filesystem inspection or shared
cleanup authorization rules.

### 5.5.3 Shared CLI infrastructure

Reusable CLI infrastructure resides under `core/`.

The CLI framework contracts and exit statuses reside in:

    core/cli/
      rudra_cli_module.dart
      rudra_exit_code.dart

Shared rendering infrastructure resides in:

    core/rendering/
      renderer.dart
      theme.dart
      terminal_text.dart
      bare/
        ansi_text.dart

The rendering infrastructure provides:

- A backend-independent `Renderer<TViewModel>` contract.
- Semantic styling roles and immutable theme definitions.
- Sanitization of untrusted terminal text.
- Approximate Unicode column measurement.
- Low-level ANSI encoding for the bare backend.
- Line-oriented reports through `TerminalOutput`, with ANSI capability
  detection, control-character escaping, aligned fields, and binary file sizes.

Concrete feature renderers do not belong in core.

Core must not import feature implementations, application
composition, or concrete filesystem target adapters.

The shared terminal text utility approximates display widths.
It does not guarantee complete Unicode grapheme-cluster or
terminal-specific layout correctness.

### 5.5.4 Renderer and SDK composition

The shared entrypoint uses `compose_cli()` to assemble features for the
build profile. It owns the SDK lifecycle, starting directory and
output destinations. The generic `RudraCli` framework registers modules,
dispatches commands and supports application-owned invocation hooks.

`compose_cli()` supplies its presentation sink to `RudraCli` for root and
command help, and to features for ordinary command output. Usage errors go to
the diagnostic sink and keep their typed exit status. These sinks default to
stdout and stderr respectively. The registered `args` command tree still
defines help text, aliases, and parser diagnostics. Development tasks forward
child output to custom sinks when supplied. With the standard streams they
inherit the terminal, keeping test progress and tool diagnostics visible.
Interactive Explorer output belongs to its injected terminal host.

The SDK-backed feature compositions receive `ProductSdkComposition`, which
keeps the working directory, connection configuration and invocation SDK
together. Features assemble their own commands and presentation. Commands
connect after validating their arguments. Help, About, invalid usage and host
management remain independent of client connectivity. An unavailable host
produces a diagnostic and exit status 69.

`ExplorerCliModule` registers `ExploreCommand`, which validates the optional
target-native directory and delegates to the Explorer feature's runner factory.
Product composition explicitly registers `WorkflowExplorerContribution` in an
`ExplorerActionRegistry`. The feature supplies its Start and Stop actions and
projects verified SDK state into the shared status and shortcut rows. Explorer
consumes the registration contract. Additional features can register through
the same product boundary.

The Explorer composition contains:

- `ExplorerController` loads verified SDK state before terminal creation. It
  owns navigation, viewport position, action dispatch and explicit post-action
  state reads. Directory listings come directly from `sdk.filesystem`.
- `ExplorerModel` holds immutable directory, history and selection snapshots.
- `ExplorerViewModel` projects the interaction and contributed display text
  into immutable header, directory and footer view models. Widgets are stateless.
- `ExplorerRunner` adapts terminal input and space to the controller and renders
  its view models using `BareExplorerRenderer` in the ANSI backend.
- `DartExplorerTerminalHost` restores terminal resources before the product
  invocation releases its SDK.

Stop receives the same verified SDK snapshot that supplied the displayed
workflow identity. Its request carries that identity and a durable operation
key. The SDK and host handle validation, idempotency and persistence.

The terminal host supplies the interactive output destination.
The renderer uses that same destination for screen updates.

Explorer-specific terminal infrastructure remains inside
features/explorer/ under ADR 0005.

The production command is:

    `rudra explore [absolute-directory]`

The existing no-argument welcome workflow and rudra ls output
contracts remain unchanged.

The development launcher continues to use the repository root
as its working directory.

`BareWelcomeRenderer` renders the composable `WelcomeScreen`
through the shared `BareWidgetRenderer`.

`WelcomeScreen` directly composes `DirectoryListingWidget`
when an SDK filesystem observation is available.

Typed inspection diagnostics are independently rendered through
`DirectoryInspectionIssuesWidget` to the configured diagnostic
output sink.

Welcome does not construct `BareFilesystemRenderer` or duplicate
filesystem listing formatting.

Controllers and commands must not construct concrete rendering
backends or terminal styling encoders.

Features must not import `ProductSdkComposition`.

Host composition owns concrete inspection adapter selection. CLI features use
the connected SDK and CLI rendering contracts.

No CLI presentation component may bypass SDK safety policy or
independently authorize destructive filesystem operations.

### 5.5.5 Filesystem presentation guarantees

Filesystem presentation is derived from SDK observations.

The CLI must not independently inspect the filesystem to prepare
display data.

The compact `rudra ls` layout preserves:

- The TYPE, LOGICAL_BYTES, PATH column order.
- SDK observation ordering.
- Explicit unknown metadata.
- Target-native path spelling.

The detailed layout preserves:

- Directory-first presentation ordering.
- Human-readable entry kinds and logical sizes.
- Observed permissions and modification timestamps.
- Explicit incomplete-inspection warnings.

Typed inspection issues remain visible through diagnostic output.

No renderer may interpret an incomplete observation as complete.

No displayed filesystem metadata constitutes cleanup authorization.

### 5.5.6 Terminal safety

Untrusted filesystem names, paths, and inspection diagnostics must
be sanitized before terminal styling is introduced.

Rendering infrastructure must prevent untrusted control sequences
from becoming executable terminal instructions.

ANSI styling is disabled by default.

Terminal capability detection belongs to the terminal host or
application composition boundary.

The initial interactive Explorer is implemented using the
bare terminal rendering backend.

`TerminalInput` converts raw input bytes into physical keys.

`ExplorerRunner` coordinates decoded terminal input and controller
presentation invalidations. It serializes admitted asynchronous
operations and coalesces pending redraws.

Ordinary keyboard input is discarded during asynchronous operations.
Termination remains available and waits for the admitted operation
to settle.

Explorer binds navigation keys to local controller operations.
Feature actions declare their own shortcuts, which the action
registry resolves from decoded keys.

DartExplorerTerminalHost manages terminal input modes, alternate
screen activation, cursor visibility, input subscriptions, signal
forwarding, and terminal restoration.

The host uses an injectable ExplorerTerminalDevice contract,
allowing lifecycle and failure behavior to be tested without
modifying the actual terminal.

Interactive Explorer requires compatible terminal input and output.
Unsupported or initially undersized terminals are rejected before
filesystem inspection begins.

The initial directory is inspected before interactive terminal
modes are enabled.

Explorer observes verified application state and synchronization
availability through the public SDK.

The controller distinguishes the latest observed application snapshot
from the snapshot incorporated into the last successful render.

Feature actions require both snapshots to match before dispatch.
The host remains authoritative for execution and workflow identity
validation.

Observation-driven presentation updates replace explicit post-action
state reads. Synchronization loss retains the directory presentation
and disables host-dependent interactions.

All filesystem observations pass through RudraSdk.filesystem.

The initial Explorer supports:

- Up and down navigation.
- Opening observed directories.
- Returning through navigation history.
- Read-only inspection of immediate directory children.
- Selection and viewport scrolling.
- Incomplete-inspection warnings.
- Controlled quitting and input EOF.
- Restoration after catchable interaction failures.

Symbolic links and regular files are not opened by Explorer.

Filesystem observations are not atomic snapshots. The interactive
Explorer does not establish cleanup authorization or secure
session-root containment.

The SDK does not yet support cancellation of an in-progress
directory listing.

Persistent inspection sessions, cleanup planning, final review,
revalidation, and execution remain future implementation work.

This completes the first interactive Explorer integration for
Block 4C.2 without changing the SDK-first architecture.

### 5.5.7 Testing boundaries

Tests must independently verify:

- Presenter transformations.
- ViewModel invariants and immutable collections.
- Exact established output formats.
- Theme and ANSI encoding behavior.
- Sanitization of untrusted terminal text.
- Typed incomplete-inspection diagnostics.
- Renderer dependency injection.
- SDK request counts and read-only behavior.

Integration tests must verify that application controllers and
commands consume SDK services without duplicating filesystem
inspection logic.

Obsolete compatibility rendering adapters must not be retained
after callers have migrated.

This architecture implements the frontend separation established
by ADR 0004 without changing SDK domain responsibilities.

## 6. TargetInspector Architecture

`TargetInspector` defines read-only observations against one target environment.

The initial interface contains four operations:

    Future<TargetCapabilities> capabilities_for(
      TargetPath path,
    );

    Future<FilesystemEntry> inspect(
      TargetPath path,
    );

    Stream<TargetPath> list_directory(
      TargetPath path,
    );

    Future<TargetPath> read_symbolic_link(
      TargetPath path,
    );

### 6.1 Inspection responsibilities

An adapter may:

- Inspect one filesystem entry.
- Enumerate immediate directory children.
- Read the stored destination of a symbolic link.
- Report available capabilities.
- Translate platform-native errors.

An adapter must not:

- Recursively traverse directories on behalf of the SDK.
- Make cleanup decisions.
- Execute cleanup operations.
- Implicitly follow a final symbolic link.
- Conceal inspection failures.
- Modify filesystem contents.

### 6.2 Directory enumeration

Directory enumeration streams immediate child paths.

The SDK determines how and when to inspect each discovered entry.

Enumeration is:

- Lazy.
- Single-subscription.
- Non-recursive.
- Unordered.
- Cancelable.
- Explicit about terminal failures.

An enumeration failure must not be represented as successful completion.

Successfully emitted paths may be retained as partial observations, but the scan remains incomplete.

### 6.3 Filesystem entries

Filesystem entry kinds include:

- Regular files.
- Directories.
- Symbolic links.
- Other special filesystem entries.

Metadata is observational and may be incomplete.

Unknown metadata must be represented explicitly.

### 6.4 Storage accounting

Logical file size, allocated storage, aggregate directory size, and estimated recoverable storage are distinct concepts.

Rudra must not present allocated bytes or logical bytes as guaranteed recoverable space.

Storage calculations must consider, where applicable:

- Hard links.
- Sparse files.
- Filesystem clones.
- Compression.
- Filesystem snapshots.
- Shared allocation.
- Incomplete observations.

The SDK owns aggregation and estimation.

### 6.5 Filesystem identity

`FilesystemIdentity` represents an object using an opaque filesystem identifier and entry identifier.

Identities are compared only within the same target and inspection context.

No cross-target identity comparison or cross-target scan aggregation is permitted within a session.

Filesystem identifiers must not be treated as permanent authorization credentials.

The persistence and execution layers must account for identity reuse and stale observations.

### 6.6 Symbolic links

Symbolic links are inspected as links, not as their destinations.

Reading a symbolic link returns its stored target without resolving it.

A dangling symbolic link remains an inspectable filesystem entry.

The SDK must not automatically traverse symbolic links during directory exploration.

Intermediate path components and filesystem mount boundaries require separate safety consideration.

### 6.7 Inspection errors

Platform-specific failures are translated into typed `TargetInspectionException` instances.

Programmatic behavior must use typed error codes rather than parsing diagnostic messages.

Incomplete inspection, unknown metadata, and operation failure must remain distinguishable.

## 7. Persistent Inspection Sessions

Rudra is a stateful application.

An inspection session represents one user's ongoing exploration, decisions, and cleanup planning.

A session is associated with exactly one originally selected root location and one target environment.

### 7.1 Single unfinished session invariant

Rudra permits one unfinished workflow per trusted operating-system user.

A user cannot start an independent second session while an unfinished session exists.

This rule applies across CLI invocations and survives application restarts.

A session may be unfinished while paused, awaiting review, or awaiting cleanup execution.

It does not need to have an actively running process.

### 7.2 Original root is immutable

The selected root location is established when the session is created.

The session's root must not change during its lifetime.

Resuming a session always restores its original root.

A new command-line path must not silently replace that root.

### 7.3 Starting Rudra with an existing session

Suppose a user starts a session at:

`/Users/Application Support`

Later, the user invokes Rudra with:

`/Users/Downloads`

Rudra must detect the existing unfinished session before creating another.

It must offer these decisions:

1. Continue the existing session at its original root.
2. Cancel the existing session and proceed with the newly requested location.

Continuing resumes the saved wizard and preserves all existing selections.

Cancelling terminates the old session without deleting any filesystem content.

Starting the new session occurs only after explicit cancellation.

The original session and its historical audit records remain available.

The same rule applies when reopening Rudra without specifying a new target.

### 7.4 Session lifecycle

The conceptual lifecycle includes:

- Created.
- Active.
- Paused.
- Awaiting review.
- Awaiting final confirmation.
- Blocked pending revalidation or review.
- Executing an approved cleanup.
- Completed.
- Cancelled.
- Interrupted execution requiring reconciliation.

The exact persistence state-machine representation will be formalized during SDK session implementation.

Completed and cancelled sessions are terminal.

An interrupted execution must not be silently restarted.

### 7.5 Session state

A persistent session must retain sufficient information to restore:

- Original root.
- Target binding.
- Lifecycle status.
- Current wizard step.
- Navigation position.
- Relevant inspection observations.
- Marked cleanup candidates.
- User decisions.
- Cleanup-plan revision.
- Relevant validation status.
- Relevant audit events.

Presentation-specific information must be separated from domain decisions.

A future Flutter client must be able to resume the same domain workflow without depending on CLI-specific screen state.

### 7.6 Concurrent invocations

Multiple Rudra processes must not be permitted to mutate the same session state concurrently.

Persistent session uniqueness and active process ownership are separate concerns.

SQLite transactions must enforce relevant persistent invariants.

The kernel releases per-user host ownership when the process terminates. Hosts retain their lock while disposal remains unconfirmed.

Reclaiming a stale process lock must never imply authorization to resume destructive execution.

## 8. Interactive Wizard

The interactive wizard is the primary workflow for inspecting and selecting cleanup candidates.

It is strictly read-only with respect to the inspected filesystem.

### 8.1 Exploration

The user can navigate through directories, inspect entries, and review available storage information.

The wizard should explain:

- What an entry appears to contain.
- Why it may consume substantial space.
- Whether it appears potentially disposable.
- Risks associated with removing it.
- Limitations or uncertainties in the inspection.

Rudra must distinguish verified facts from heuristics and estimates.

### 8.2 Marking candidates

The user may mark an item for potential cleanup.

A mark records a proposed action in the session.

It does not delete anything.

The user may unmark or revisit a candidate before final approval.

Each candidate must retain enough information to identify the item and establish the state on which the decision was based.

### 8.3 Global cleanup list

Selections made throughout the wizard contribute to one session-wide cleanup plan.

The global cleanup list must support:

- Viewing all selected candidates.
- Revisiting individual selections.
- Removing candidates from the plan.
- Displaying available size estimates.
- Explaining known risks.
- Detecting overlapping selections.
- Resolving conflicts before approval.

Marking both a parent directory and an item inside it must not result in double-counted reclaim estimates or duplicate deletion operations.

### 8.4 Wizard persistence

Navigation, marking, unmarking, and review progress must be persistable.

The user can pause or exit the wizard without losing the cleanup plan.

Restoring a session must not implicitly execute the pending cleanup.

Previous observations are potentially stale and must be treated accordingly.

### 8.5 Separation of presentation and domain state

The wizard's visual implementation does not own cleanup authority.

The SDK maintains the authoritative domain state.

The terminal interface presents state and passes explicit user decisions to the SDK.

Nocterm or Flutter must not introduce separate cleanup authorization rules.

## 9. CleanupPlan Architecture

`CleanupPlan` is a conceptual domain model representing the user's collection of proposed cleanup actions.

Its implementation belongs in the SDK.

The plan is not an executable script.

### 9.1 Candidate observations

Each selected candidate must retain sufficient baseline evidence from the selection or subsequent explicit review.

Relevant evidence may include:

- Target binding.
- Original path.
- Filesystem entry kind.
- Available filesystem identity.
- Logical and allocated size observations.
- Relevant timestamps.
- Symbolic-link destination where applicable.
- Relevant permission observations.
- Directory membership or subtree evidence.
- Inspection completeness.
- Selection and review timestamps.
- Plan revision.

The exact schema is deferred to the session and cleanup-plan implementation.

### 9.2 Directory selections

A directory selection must not automatically authorize deletion of files introduced after the selection.

Rudra must have sufficient evidence of the selected directory's relevant contents and state to determine whether its cleanup scope has changed.

A directory's own metadata is insufficient to prove that its subtree remains unchanged.

If the required evidence is incomplete or unavailable, the candidate cannot be approved for execution until a sufficient current review is performed.

### 9.3 Plan revisions

Marking, unmarking, changing scope, or reapproving altered candidates changes the cleanup plan.

Final approval must be bound to a specific, immutable plan revision.

Changing the approved plan invalidates the prior execution approval.

### 9.4 Planning and authorization

The following must remain separate:

1. A candidate was marked.
2. A candidate was inspected and validated.
3. The complete plan was approved.
4. An operation was attempted.
5. An operation succeeded or failed.

Neither prior selection nor prior validation is sufficient to execute a changed plan.

## 10. Pre-Execution Verification

Rudra must perform a complete pre-execution validation before performing any destructive operation.

### 10.1 Global preflight barrier

All candidates must pass preflight validation before cleanup execution begins.

If any candidate has changed, is missing required evidence, or cannot be verified, the entire cleanup execution must remain blocked.

Rudra must not begin deleting other candidates while unresolved preflight failures remain.

### 10.2 Detecting changes

Relevant changes include, but are not limited to:

- A path now refers to a different filesystem object.
- Filesystem identity has changed.
- Entry type has changed.
- A file has been modified or replaced.
- A symbolic-link destination has changed.
- Directory contents have been added, removed, or replaced.
- Required metadata is missing or contradictory.
- The target filesystem has become unavailable.
- Inspection cannot be completed.
- A filesystem boundary or relevant access condition has changed.

The exact comparison rules must be conservative and documented.

Timestamps or textual path comparisons alone are insufficient to establish object identity.

### 10.3 User notification

When a relevant change is detected, Rudra must:

1. Stop before cleanup execution.
2. Present the originally selected candidate.
3. Present the current observation.
4. Explain detected differences.
5. Identify unavailable or unverifiable information.
6. Return the affected candidate to review.
7. Require explicit renewed approval.

The message must clearly communicate that the filesystem has changed since the original selection.

Rudra must not silently update the selection and continue.

### 10.4 Reapproval

Reapproval is an explicit user decision.

It must refer to the newly inspected state, not the original stale observation.

Once all affected candidates have been reviewed, Rudra must present the complete updated plan again.

The user must explicitly confirm that complete plan before execution can begin.

### 10.5 Unknown state

If Rudra cannot establish whether a candidate is unchanged, it must treat the candidate as unverified.

Unknown is not equivalent to unchanged.

A candidate without sufficient verification evidence must not be deleted.

## 11. Cleanup Execution

Cleanup execution is a separate, explicitly authorized workflow.

The execution component must not be part of `TargetInspector`.

### 11.1 Execution prerequisites

Execution requires:

- An existing cleanup plan.
- A fully validated current plan revision.
- No unresolved selection conflicts.
- No unresolved filesystem changes.
- No unverified required candidates.
- Explicit user confirmation of the complete plan.
- An available platform execution mechanism capable of enforcing required safety guarantees.

### 11.2 Revalidation at the operation boundary

A successful global preflight does not eliminate the possibility of subsequent filesystem changes.

Immediately before each destructive operation, the executor must verify that it is operating on the approved object.

Path replacement, identity changes, newly introduced contents, or unavailable safeguards must block the affected operation.

Where necessary, platform-supported object handles and directory-relative operations must be used to avoid unsafe path-based check-then-act behavior.

A simple inspect-then-delete sequence is not automatically race-safe.

If required safeguards cannot be provided, the operation must not execute.

### 11.3 No inherited authorization

Approval never automatically transfers to:

- A replacement file at the same path.
- A newly created directory child.
- A changed symbolic-link destination.
- A different filesystem object with similar metadata.
- Another session.
- A revised cleanup plan.

### 11.4 Execution failures

Cleanup is not assumed to be atomic across multiple filesystem operations.

Rudra must persist per-operation outcomes and support accurate reporting of partial execution.

If execution is interrupted, the application must not claim completion.

Automatic restart or continuation of interrupted destructive operations is prohibited.

Recovery requires reconciliation and an explicit user decision, with fresh validation and authorization before further cleanup.

### 11.5 Session cancellation

Cancelling an inspection session only changes session state.

It must not invoke cleanup execution.

Cancelling a session and cancelling an in-progress execution are separate concerns and require separate domain semantics.

The execution-cancellation model will be formalized before destructive functionality is implemented.

### 11.6 Direct regular-file pruning

The connected SDK exposes reusable pruning independently of scanning, analysis,
and workflow cleanup. A pruning review binds the configured target, exact
historical observations and complete selection to the current authenticated
session. Confirmation consumes that review identity once. The gatekeeper
validates the entire set and verifies each file again before its durable
attempt. An adapter must enforce identity and name binding at the native
operation boundary, including the absence of symbolic-link traversal.

The production macOS adapter supplies no-follow metadata inspection and
rejects removal at preflight. Darwin's public removal interface does not
accept expected file identity. See
[ADR 0006](decisions/0006-event-sourced-workflow-architecture.md#116-direct-regular-file-pruning).

A separate owner-scoped SQLite journal records the authorization, preflight,
attempts and terminal outcomes. After interruption the host reconciles the
latest durable revision against observed filesystem state without replaying
removal. Recorded success describes removal of a reviewed directory entry.
Logical size, allocation, and space reclaimed have separate semantics.

## 12. Persistence and Audit Architecture

SQLite stores the authoritative workflow journal, submission state and unfinished-workflow projections in one machine-wide database. Hosts own independent connections and owner-scoped application contexts. The domain model remains independent of SQL.

### 12.1 Persistence responsibilities

Persistence must support:

- Durable session creation and lifecycle transitions.
- Restoration of wizard progress.
- Cleanup candidate selection history.
- Inspection baselines.
- Cleanup-plan revisions.
- Validation outcomes.
- Explicit approval records.
- Execution attempts and results.
- Recovery and interruption information.

### 12.2 Transactional consistency

Session transitions and their associated audit events must be persisted consistently.

A session must not appear approved if its corresponding approval event or plan revision was not durably recorded.

Concurrent processes must not be able to create conflicting active session states.

### 12.3 Audit history

Audit history must preserve the distinction between user intent and actual filesystem effects.

At minimum, execution history must identify which candidate was involved, the approved plan revision, validation result, attempted action, and observed outcome.

Audit records must not claim successful deletion when an operation was skipped, interrupted, or failed.

Sensitive filesystem paths and metadata must be handled carefully in diagnostics and exported records.

### 12.4 Recovery

On startup, Rudra must detect unfinished sessions and unresolved execution states.

Session restoration may resume the dry-run wizard.

An interrupted destructive execution must never resume automatically.

Recovery must reconcile the persisted journal with current filesystem observations before any further user-authorized cleanup.

## 13. Target and Scan Boundaries

A workflow has one immutable original root and target binding.

A standalone scan has an independent immutable base scope and target
binding. The base may identify a directory or a regular file.

A scan SHALL NOT silently change its established scope or
start inspecting an unrelated target.

Workflow-associated scanning must additionally respect the
workflow's established scope.

The SDK composes independently reusable filesystem scope,
tree-shaking, traversal and analysis capabilities for scanning.

Scope resolution tree shakes selection declarations without
filesystem I/O. Directory selections inherit to descendants
unless explicitly excluded; re-including a descendant of an
excluded directory does not include unrelated siblings.

An explicitly empty scope never falls back to the entire base.

Native root establishment remains a separate safety responsibility.

Standalone scanning does not require an active workflow.

See [ADR 0009 — Filesystem Scanning and Analysis](decisions/0009-filesystem-scanning-and-analysis.md).

### 13.1 Path semantics

Target paths are interpreted according to the target operating system.

Textual path-prefix checks are insufficient to enforce filesystem containment.

The design must account for path normalization differences, symbolic links in intermediate components, mount points, and concurrent filesystem changes.

The initial POSIX lexical path policy preserves exact component
spelling and rejects relative paths, repeated separators and
ambiguous traversal components.

Lexical ancestry does not establish native filesystem identity.

Native declaration spelling verification detects case-equivalent
and Unicode-equivalent aliases where supported by the target.

Detected ambiguity or unavailable required spelling evidence
prevents further traversal of the affected branch.

### 13.2 Symbolic-link boundaries

Recursive inspection must not automatically follow symbolic links.

The presence of a symbolic link must not expand the cleanup scope.

The macOS traversal adapter establishes a native base directory
or regular-file root.

Explicitly requested ancestor aliases may be resolved during
root establishment. Final symbolic-link roots are rejected.

Descendant directory acquisition and inspection use immediate
descriptor-relative operations.

Opened directory identities and established ancestor relationships
are revalidated around native traversal operations.

Detected replacement or containment uncertainty prevents further
access through the affected relationship.

Descriptor-relative traversal and repeated identity verification
do not establish an atomic filesystem namespace snapshot.
Concurrent namespace changes between verification operations
remain possible.

### 13.3 Mounted filesystems

Filesystem boundaries are distinct from workflow and scan
identity boundaries.

The initial recursive scanner remains within the established
root filesystem identity.

Entries belonging to a different filesystem identity are
excluded from traversal and analysis.

Unavailable identity information must not be interpreted
as proof that a filesystem boundary has been satisfied.

The effective traversal policy and relevant exclusions belong to
scan execution and traversal coverage, outside `AnalysisReport`.

Cross-filesystem traversal configuration is deferred.

### 13.4 Target isolation

A session must not combine cleanup candidates from unrelated target environments.

Filesystem identity comparisons and cleanup authorization remain scoped to the session's target.

### 13.5 Scanning and analysis

Analysis is an independently reusable foundational capability.
Scanning is a composite SDK application feature.

An immutable scan job describes the requested scope, traversal
policy and analytical operations independently of its origin.
Scope resolution precedes recursive traversal.

Filesystem inspection obtains native filesystem facts independently
of traversal orchestration. Native traversal resources are owned
behind portable target contracts, not by filesystem observation data.

Filesystem observations represent inspected entries and
inspection issues.

Incremental traversal follows the effective scope, applying policies
as it visits entries and ignoring excluded branches rather than
scanning everything and filtering afterwards. Scope and traversal
decisions are distinct from analytical observation filters.

Analytical consumers interpret those observations and produce
typed, immutable analytical artifacts. Intelligent analysis and
plugin design are deferred to a future epic.

An `AnalysisReport` contains only immutable finalized analytical
artifacts. Scanning combines the report with scan identity, scope,
traversal policy, observation interval and traversal coverage.
Analytical completeness and traversal coverage remain independently
meaningful.

Multiple analyzers may consume one filesystem observation
stream.

Production scanning and its composed analysis execute through the
authoritative host.

Connected frontends consume scan operations and finalized reports through the
SDK. Epic 8D uses short session-scoped status requests for current progress,
bounded diagnostics and the terminal report. Host-wide reactive scan state
and reconnectable reports remain in the roadmap. The progress feature contributes
immutable `ProgressState` through its feature-owned key, accessor, source
and codec. Its domain retains one current or terminal execution until
explicit retirement. Progress measures observations independently
of analyzers. Ordinary 250 ms ticks and the execution boundary capture
monotonic times before queued processing. Terminal measurements follow
their own accepted entries and issues. An authoritative status or ranking
can be available while `ScanSnapshot.observations_pending` is true. Scan
replacement separates source lifetimes and private session audiences. The playground renders independently at 80 ms. The product
command renders on status reads paced at 125 ms. With an unknown
total workload, presentation reports actual measurements and indeterminate
activity, not an estimated completion percentage.

The independent diagnostics package contributes immutable
`InspectionDiagnosticsState` using its own source, key and codec. It retains
one aggregate per distinct error category, operation and exact affected path
within the configured budget. Excess locations contribute to an omitted count.
A pure grouping capability builds a prefix forest using target path semantics,
then greedily refines disjoint groups within a supplied presentation budget.
Exact paths remain when they fit; otherwise discounted location utility favors
specific concentrations of failures. Direct and descendant counts remain
separate, and retained records hidden by presentation remain available in the snapshot.
The requested base is never a derived aggregate. No filesystem I/O is needed.
The development playground composes both slices through the
existing state coordinator. Ordinary snapshots can arrive independently;
the terminal presentation awaits finalized correlated diagnostics when
that domain is present. The product scan caps the retained diagnostic
sample at 32 distinct locations and reports execution-wide totals from
progress and coverage. Full local retention requires explicit configuration.

Standalone scan identity and lifecycle remain independent of
workflow identity and lifecycle.

Epic 8D retains scan metadata and finalized artifacts for the admitting
session. Future durable scan storage remains independent of workflow history.

Individual filesystem observations, transient telemetry and execution-local
diagnostics stay outside the workflow event journal.

Analytical artifacts describe historical observations and do
not constitute cleanup authorization.

The governing architectural decision is
[ADR 0009 — Filesystem Scanning and Analysis](decisions/0009-filesystem-scanning-and-analysis.md).

## 14. Testing Architecture

Rudra uses layered testing.

### 14.1 Contract tests

Pure-Dart contracts must be tested without native filesystem dependencies.

Tests verify:

- Model invariants.
- Typed errors.
- Missing metadata.
- Identity semantics.
- Capability semantics.
- Directory enumeration contracts.
- Symbolic-link behavior.
- Stream cancellation.
- Partial enumeration failures.

### 14.2 Conformance tests

A shared `TargetInspector` conformance test suite verifies behavior against known fixture layouts.

In-memory tests demonstrate contract usability.

Concrete target adapters must run their own conformance and native integration tests.

An in-memory fixture does not prove that a native adapter is safe.

### 14.3 SDK tests

SDK tests must cover:

- Traversal and aggregation.
- Session lifecycle.
- Single unfinished session enforcement.
- Wizard resume and progress restoration.
- Marking and unmarking.
- Cleanup-plan revisions.
- Overlapping selections.
- Validation failures.
- Changed filesystem observations.
- Approval invalidation.
- Recovery and interruption behavior.

### 14.4 Destructive-operation tests

Future destructive-operation tests must use tightly controlled, disposable fixtures.

They must never target arbitrary user directories or developer machine caches.

Tests must prove that mutation cannot occur without explicit authorization and required validation.

Fault injection must cover races, missing objects, changed identities, partial failures, and interrupted execution.

## 15. Documentation and Decision Records

This document defines Rudra's architectural baseline.

`docs/DEVELOPMENT.md` defines implementation, testing, documentation, and verification standards.

Architectural Decision Records live under:

`docs/decisions/`

Significant architectural choices must be documented with their context, alternatives, consequences, and current status.

An architectural rule must not be silently changed through a local implementation convenience.

## 16. Current Implementation Status

**Status date:** 2026-12-25

### 16.1 Implemented foundations

The repository contains:

- Dart Pub Workspaces monorepo.
- Modular CLI framework and explicit module registration.
- Shared CLI entry point with typed production and development availability.
- Typed application exit codes.
- Workspace formatting, analysis, testing, and build commands.
- Platform-independent target contracts.
- macOS native target inspection adapter.
- Pure-Dart Rudra SDK.
- SDK-backed directory listing.
- Connected production SDK and authoritative host-side target inspection.
- Per-user host exclusivity and owner-scoped SQLite workflow persistence.
- Managed macOS host installation, explicit runtime lifecycle and optional
  login startup.
- Extensible composite SDK state and independent state contributions.
- Scope-guided filesystem traversal and incremental largest-file analysis.
- Execution-local progress and independent CLI activity presentation in
  the development playground.
- Structured validation, bounded latest-value observation and reusable
  terminal geometry and ANSI control encoding.
- Read-only `rudra ls` command.
- SDK-backed welcome workflow.
- Feature-specific presenters and immutable view models.
- Generic CLI rendering contract.
- Bare terminal renderers.
- Terminal text sanitization and semantic styling.
- Explorer MVC with registered feature actions and authoritative
  reactive SDK state observation.
- Explorer keyboard-input decoder.

### 16.2 CLI architecture

ADR 0004 establishes the SDK-first application architecture.

ADR 0005 establishes the feature-first CLI organization.

CLI features reside under `apps/cli/lib/src/features/`.

Reusable CLI infrastructure resides under `apps/cli/lib/src/core/`.

The welcome, filesystem, scan, workflow and Explorer features use connected public
SDK services. Explorer navigation is transient and read-only. Explicit Explorer
Start and Stop actions submit durable workflow intentions through the host.

### 16.3 Verification

The [Epic 9 verification record](epics/rudra-epic-9-publication-and-observation.md)
tracks the current package suites and build checks. Automated checks and
synthetic benchmarks cannot establish privileged installation acceptance
or production filesystem performance.

### 16.4 Not yet implemented

The following remain future development work:

- Durable scan reports and reconnectable scan lifecycle state.
- Persistent dry-run workflow cleanup planning, quarantine and restoration.
- Identity-bound permanent removal on macOS and other native targets.
- Windows and Linux target adapters.
- Flutter desktop and mobile frontends.

The current read-only inspection implementation does not provide
cleanup execution capabilities.

The safety requirements in this document remain binding on all
future implementations.

## 17. Deferred Decisions

The following require further design work before implementation:

- Final terminal UI framework selection.
- Concrete persistent session schema.
- Process ownership and stale-lock recovery.
- Exact candidate snapshot representation.
- Directory subtree fingerprinting strategy.
- Precise cleanup-plan conflict policy.
- Per-platform safe mutation mechanisms.
- Mount-boundary traversal policy.
- Execution cancellation and recovery model.
- Audit retention and export policy.
- Future Windows and Linux implementations.
- Future Flutter application composition.

Deferred decisions must not weaken the foundational safety invariants.

## 18. Architectural Acceptance Criteria

Rudra's architecture is compliant only when the following remain true:

1. Exploration cannot execute cleanup.
2. Marking a candidate cannot execute cleanup.
3. A session has one immutable original root.
4. Only one unfinished session exists per Rudra user profile.
5. A new invocation cannot silently replace an unfinished session.
6. Session decisions and wizard progress can survive restarts.
7. The SDK remains independent of CLI and Flutter presentation.
8. Target inspection remains separate from cleanup execution.
9. Cleanup requires explicit approval of a complete plan.
10. Every candidate is revalidated before execution.
11. Changed or unverifiable candidates block global preflight.
12. A changed plan requires renewed review and confirmation.
13. Runtime object changes cannot inherit previous approval.
14. Interrupted execution cannot restart automatically.
15. Actual execution results are distinguished from intentions.
16. No unsupported safety guarantee is silently assumed.

These invariants take precedence over convenience, performance optimization, and implementation simplicity.
