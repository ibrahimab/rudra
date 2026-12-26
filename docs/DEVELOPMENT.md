
# Rudra — Development Standards

**Version:** 1.1  
**Last updated:** 2026-12-05
**Status:** Active development standard

## 1. Purpose

This document establishes the mandatory coding, documentation, testing, verification, and implementation standards for Rudra.

It applies to all packages, applications, adapters, development tools, and automated tests in the repository.

The objectives are:

- Maintain a clear and predictable codebase.
- Preserve architectural boundaries.
- Ensure filesystem inspection remains safe.
- Make all cleanup behavior explicitly user-directed.
- Prevent regressions through automated testing.
- Produce thoroughly documented, maintainable code.
- Support incremental development without unnecessary rewrites.

`docs/ARCHITECTURE.md` is the architectural baseline.

This document governs how that architecture is implemented.

Architectural Decision Records are maintained under:

`docs/decisions/`

## 2. Development Philosophy

### 2.1 Incremental development

Development proceeds through small, focused implementation blocks.

Each block should have:

1. A clearly defined objective.
2. Relevant architectural context.
3. Explicit implementation boundaries.
4. Documented code.
5. Automated tests.
6. Verification commands.
7. A clear completion condition.

Do not combine unrelated refactoring with feature implementation.

### 2.2 Preserve working implementations

Existing working code must not be replaced unnecessarily.

Before modifying an established component:

- Understand its current responsibilities.
- Identify the specific deficiency.
- Prefer the smallest correct change.
- Preserve public behavior unless a deliberate change is agreed.
- Update affected tests and documentation.

A usage error must not automatically trigger architectural refactoring.

Proposed architectural changes must be explained before implementation.

### 2.3 One file at a time

Code contributions should be presented file by file.

Each file must have:

- Its repository-relative path.
- Complete code when creating a new file.
- Focused changes when modifying an existing file.
- An explanation of its responsibilities.
- Relevant tests.

Generated ZIP archives are not the default delivery format.

The development workflow must support manually typing or copying each file into the repository.

When a complete file replacement is explicitly requested, provide the entire file.

### 2.4 No premature abstraction

Introduce abstractions when they establish a necessary architectural boundary, support multiple implementations, or express a meaningful domain concept.

Do not create general-purpose frameworks merely because they might become useful later.

Prefer explicit, understandable code over speculative extensibility.

## 3. Language and Tooling

Rudra uses Dart with Pub Workspaces.

### 3.1 Dart version

Dart 3.6 or newer is the architectural baseline.

The actual workspace SDK constraint remains authoritative for supported language features.

Do not introduce language features that violate the configured SDK constraint.

### 3.2 Package management

Use Dart Pub Workspaces.

Dependencies must be declared in the appropriate package.

Avoid introducing unnecessary dependencies.

Platform-specific dependencies must remain isolated in their corresponding adapters.

### 3.3 Code formatting

All Dart code must be formatted using the Dart formatter.

From the project root:

    ./rudra format

Formatting must not be treated as optional.

### 3.4 Static analysis

All code must pass the repository's analyzer configuration.

Run:

    ./rudra analyze

Do not suppress analyzer warnings merely to make the verification pipeline green.

If suppression is necessary, document the reason and keep its scope minimal.

### 3.5 Verification scope

Individual implementation slices require targeted verification of
added, modified and removed functionality, including affected
consumers. Apply formatting and static analysis to the affected
code and run the relevant automated tests. Broaden verification
when shared contracts or other foundational changes warrant it.

The authoritative full repository verification command is:

    ./rudra check

It verifies dependency resolution, formatting, static analysis, and applicable workspace tests.

Full workspace verification is mandatory at epic closure and earlier
when a foundational change warrants it. Document the verification
scope and any unexecuted or failed checks.

### 3.5.1 Convenient verification

The development-only `verify` command formats source files
before running the existing repository quality gate.

Examples:

    ./rudra verify
    ./rudra verify all
    ./rudra verify sqlite
    ./rudra verify sdk
    ./rudra verify cli
    ./rudra verify contracts
    ./rudra verify macos

Full workspace package names are also accepted.

Verification stops on the first failure and preserves its
exit status.

Unlike `check`, `verify` applies Dart formatting automatically.
Neither command performs Git diff validation.

### 3.6 Selective testing

The root development launcher supports:

    ./rudra test

Use the existing command's supported filters for focused testing.
Select tests based on the change and its affected consumers, in
accordance with section 3.5. Run full verification at epic closure
or when the change warrants it.

### 3.6.1 SDK playground

The development-only playground permits direct experimentation with
portable SDK capabilities without host connectivity. It does not
establish an alternative production execution path.

The original traversal experiment remains available:

    ./rudra playground
    ./rudra playground traversal

The largest-files experiment composes scope, tree shaking, traversal
and analysis using a directory or regular-file root on macOS:

    ./rudra playground largest-files /absolute/path
    ./rudra playground largest-files --limit 20 /absolute/path

The candidate limit defaults to ten and must be positive. Traversal
coverage and analytical completeness are displayed separately.
Logical and allocated sizes are historical observations, not reclaimable
storage. Cancelled traversal does not finalize an analysis report.
The experiment does not persist observations or change workflow state.

The largest-files playground composes `ProgressSource` and
`InspectionDiagnosticsSource` against an execution-local `EventRegistry`.
Progress measures entries and issues. Diagnostics receive only issues and
aggregate by error code, operation and exact affected path. Required
analysis runs through an awaited, ordered collection. The local
`coordinate_state` composition retains both independent slices using
`StateSliceSource`, `RudraState` and feature-owned codecs. No connected SDK,
workflow database or synthetic workflow state is needed.

The execution measures every observation and produces immutable progress
snapshots at 250 ms sampling boundaries. The clock stops at execution
completion. The playground joins the final progress and diagnostic
prefixes explicitly for its summary. Diagnostics sample changes at 250 ms
and publish the final aggregate once all accepted issues have settled. The slices share an execution correlation
identifier but ordinary snapshots are not an atomic measurement pair.
Live throughput is the interval observation rate. The terminal summary
uses the execution-wide average. Zero-duration rates are unavailable.
The CLI feature renders at 80 ms intervals independently of observations.
Its indeterminate activity indicator describes an active execution, not
completion percentage. Synchronous native calls can delay timers.
A live inline region is used only when terminal geometry and capabilities
permit it; resized or unsuitable terminals fall back to a line-oriented summary.
Redirected output receives a terminal summary without animation sequences.
The latest observed path appears only in the live view so the permanent
analytical report remains a report of ranked candidates.

The live inspection breakdown reserves eight rows. The complete active
widget requires at least 24 terminal rows, including cursor safety space.
The breakdown uses diagnostic counts, with operation headings separate from
path rows. Groups represent failed observations at or below a lexical
ancestor, not proof of a denied ancestor or an operating-system permission
policy. Omitted group counts describe observations rather than distinct
filesystem objects. The presentation budget is independent of the retention budget.
The source tracks omitted occurrences when the location cap is reached.

On macOS, Ctrl-C during a terminal invocation requests cooperative traversal
cancellation. Terminal cancellation is established after resource release.
The playground finalizes diagnostics before publishing terminal progress and
retains both slices through final presentation. It cancels observation before
closing either source. The product scan retains 32 distinct diagnostic identities.
The playground uses the source default of 256.

Verify the analysis package and its consumers using:

    ./rudra verify rudra_analysis
    ./rudra verify sdk
    ./rudra verify cli

Run full workspace verification for foundational changes and verify
production exclusion of the playground using `./rudra build`.

### 3.6.2 Application-state contributions

Define a feature-owned immutable `StateSlice` with a stable namespaced
`StateSliceKey<T>`. Keep source validation, immutable value production and
strict payload validation in that feature. Pair its typed stream factory
and `StateSliceCodec<T>` in a `StateSliceSource<T>` at the trusted host
composition boundary. Register the same codec in the connected SDK
configuration.

```dart
final source = StateSliceSource(
  codec: feature_codec,
  observe: owner_application.observe_state,
);
// Pass [source] in the additional_state_sources constructor argument.
final sdk = RudraSdk(additional_state_codecs: [feature_codec]);
try {
  await sdk.connect();
  final value = (await sdk.read_state()).require_slice(feature_key);
  print(value);
} finally {
  await sdk.close();
}
```

Every registered slice is required. The source must first emit validated
state, represent established emptiness as a value, and stay open for the
observation lifetime. Test concrete type round trips, payload rejection,
independent updates and connected delivery. Workflow-owned API selectors
such as `state.workflows` can remain available through extensions.

### 3.6.3 Interactive scan and direct pruning

With the macOS host running, scan a readable absolute directory or regular
file through the product command.

    ./rudra scan "$HOME"

Up and Down move through the historical ranking. Space toggles individual
marks and P opens the complete pruning review. Use Up and Down to see all
review pages, Y to confirm, N to go back, or Q to quit. Redirected output
contains the scan report in plain text. Logical size and allocation describe
the file when scanned. The pruning transcript records the separate execution.

On the current macOS adapter, an otherwise valid confirmation records
a blocked result and exits with status 2. A denied or incomplete scan can also
produce a useful report, with traversal coverage and analytical completeness
reported independently. If communication fails during confirmation, use the
execution identity with `RudraSdk.pruning.read(id)` after reconnecting to
reconcile the outcome. Treat the confirmed identity as consumed.

Launch acceptance against explicitly created disposable fixtures. The macOS
native test verifies symlink handling and the fail-closed removal decision.
Connected fixture tests exercise successful removal using an injected adapter
restricted to the files owned by that test. Production removal requires
the native safeguard documented in
[ADR 0006](decisions/0006-event-sourced-workflow-architecture.md#116-direct-regular-file-pruning).

### 3.6.4 Observation development

Resolve `events.publisher<T>()` once per producer. Publish the exact contract
that subscribers register for. Keep required validation, ordered analysis
and durable writes on their awaited paths. Add optional projections in
feature modules and register them at composition. Do not select a percentage
without a reliable total. Use the existing CLI rendering cadence independently
of sampling and avoid logging paths by default.

Attach before publication. Keep the handle. Call `cancel()` to stop admission
and await `done` outside the callback when required. For a live prefix, use
`await handle.drain()`. Never wait inside the same FIFO for its own work.
Use one `EventSequence` for facts needing cross-type order. Return futures
for async handlers. Keep CPU work short or use a consumer-owned worker on
sendable batches. `retire()` is graceful. Reserve `abort()` and `discard()`
for explicit loss and inspect the counts. Test lag with a completer and
an independent handle rather than elapsed-time assertions.

Call `await reporter.report()` for an immutable window. Keep it open through
`await sdk.scans.drain_captures()` when the caller wants a remote transfer.
A terminal status read can precede both measurements and collection.
Use the report's integrity and the scan's coverage independently.

See the [SDK examples](epics/rudra-epic-9-publication-and-observation.md) and
[benchmark protocol](observation-production-benchmarks.md). The benchmarks use
synthetic inputs with no traversal. Run them sequentially outside the test
suite to reduce measurement noise.

    mkdir -p tmp
    dart run observation_benchmark.dart direct production
    dart compile exe observation_dispatch_cost_benchmark.dart -o tmp/dispatch_cost_probe
    tmp/dispatch_cost_probe
    dart run observation_capabilities_benchmark.dart
    dart compile exe observation_backlog_benchmark.dart -o tmp/backlog
    tmp/backlog distinct
    tmp/backlog inlineCpu
    tmp/backlog workerCpu
    (cd packages/events && dart test -c exe)
    ./rudra verify rudra_events
    ./rudra verify rudra_telemetry
    ./rudra verify rudra_diagnostics
    ./rudra verify rudra_progress
    ./rudra verify rudra_analysis

At closure run `./rudra check`, `./rudra build` and `git diff --check`.
The root has no test directory. Workspace discovery includes all capability
packages automatically.

### 3.7 Production builds

The production build command is:

    ./rudra build

On macOS, the build packages and signs the GUI-less application under
`build/rudra-cli/bundle/Rudra.app`. Run
`build/rudra-cli/bundle/Rudra.app/Contents/MacOS/rudra` with the app intact.
Dart's SQLite and Objective-C native libraries reside in `Contents/lib`.
The build compiles the shared Dart entrypoint in the default production
profile. It checks generated help and verifies that the executable rejects
development paths and aliases from the declared command tree.

Use `./rudra` for the development profile. It sets
`--define=rudra.development=true` when invoking Dart and resolves the checkout
root before running. For a source run with production command availability,
use `dart run apps/cli/bin/rudra.dart --help`.

Release builds can select a stable macOS signing identity from the
build account's Keychain.

    RUDRA_MACOS_SIGNING_IDENTITY="Developer ID Application: Example (TEAMID)" ./rudra build

Without this setting the build uses ad hoc signing for local development.
Use the same signing identity and bundle identifier across release upgrades
so macOS can recognize the application for privacy decisions. The login
agent declares its association with the Rudra application bundle.

#### Native macOS executable installation

Native executable installation consumes an explicitly supplied,
already compiled production bundle. The installer does not invoke
the compiler or discover artifacts through compiler output.

The machine-wide executable bundle is installed at:

    /Library/Application Support/Rudra.app/

The production executable is located at:

    /Library/Application Support/Rudra.app/Contents/MacOS/rudra

Executable resources remain separate from the group-writable
application data directory.

Installed bundle directories and executable files use administrator
ownership, the wheel group and POSIX 0755 permissions. Other regular
bundle files use POSIX 0644 permissions.

The complete relative bundle layout is retained, including bundled
native libraries and additional supporting assets.

Source artifacts and their controlling identities must be explicitly
trusted by the administrator. Native inspection rejects symbolic links,
multiply linked regular files, extended ACLs, special permission bits
and non-owner write permissions.

Production source ancestors must satisfy the native trusted ownership
and canonical path requirements. The standard macOS ACL denying deletion
to everyone is accepted on ancestors. Other extended ACLs block provisioning.

New bundles are prepared in a private staging directory on the
destination filesystem. Prepared contents and native metadata are
verified before publication into the administrator-controlled
destination parent.

Publication requires exclusive machine-wide installation ownership.
Existing destination resources are not deliberately replaced.

Repeated installation verifies relative resource layout, normalized
permissions and byte-for-byte file equivalence.

A differing installed bundle requires a separate explicit upgrade
operation. Automatic executable upgrades are not implemented.

Verification without the original source establishes installed
filesystem structure and security metadata only.

Executable authenticity, CPU architecture compatibility and native
library loading require separate acceptance verification.

Installation does not execute supplied binaries with administrator
privileges.

Ordinary per-user uninstallation retains the shared executable bundle.
Removing the machine-wide executable bundle requires a separate
explicitly authorized operation.

Production installer composition exposes explicit host plan, install,
verify and uninstall commands.

The installer consumes a compiled bundle through an explicitly
supplied absolute source path. It does not invoke development tooling.

Native installation commands distinguish the administrator executing
installation from the explicitly selected intended operating-system user.

Use `./rudra host start` as the intended user for managed startup. When
resources are missing, the development launcher builds the app after the
host's provisioning prompt is accepted and invokes the installer with
administrator authorization. In the user's graphical macOS session,
explicit startup opens the installed app through Launch Services so the
app owns the host's privacy attribution. Login registration is a separate
choice.
Use `./rudra host stop` to stop the managed host and
`./rudra host start --foreground` for independently controlled execution.
Explicit installation accepts the complete `Rudra.app` path as `--bundle`.
Per-user uninstall unregisters the signed app's agent in the intended
user's login context before removing private runtime resources.

### 3.8 Drift code generation and migrations

Rudra uses Drift for SQLite persistence and schema evolution.

To regenerate Drift source code:

    ./rudra generate

To generate versioned migration artifacts:

    ./rudra migrate

The migrate command performs:

1. Workspace dependency resolution.
2. Drift schema snapshot and migration generation.
3. Drift source generation using build_runner.
4. Workspace formatting.
5. Workspace static analysis.
6. All workspace tests.

Both commands stop at the first failed stage.

Migration behavior is implemented separately in the
database's MigrationStrategy. The migrate command does not
upgrade application database files.

Generated schema snapshots, migration helpers, and generated
Dart source files belong in version control.

Do not manually edit generated code.

Neither command runs Git diff validation.

### Native acceptance flows

The repository launcher exposes development-only acceptance commands
on macOS. Each run selects its scenario explicitly.

```bash
./rudra flow list
./rudra flow run macos-host-installation --scenario fresh-installation
```

Without `--allow-system-changes`, the command previews the selected
scenario. It checks native prerequisites and runs the compiled CLI's
read-only `host plan` against `--bundle` or the existing checkout build
for a fresh preview. It compares managed resources before and after.
The preview writes its report and copies a bundle only when the
developer explicitly supplies both `--bundle` and `--retain-in`.

#### Fresh installation and existing installation regression

- **`fresh-installation`** requires an absent private runtime for the
  intended user. It exercises provisioning, idempotency, relocated
  execution, authenticated communication, install and uninstall
  contention, graceful shutdown, guarded removal, and reinstallation.
  It also exercises managed startup and explicit login changes on the
  run-created private runtime. Use a disposable account in an ordinary
  graphical login session, with both its Rudra runtime and login
  registration initially absent.
  If runtime creation or ownership provenance is unconfirmed, acceptance
  stays blocked or incomplete. Compatible shared resources can be retained.
- **`existing-installation`** requires a satisfied production installation
  and an explicit `--bundle` with the original compiled bytes. It verifies
  native resources, source equivalence, idempotency, relocated execution,
  authenticated communication, competing install and host startup, and
  graceful shutdown. The removal stage is outside the scenario. Regression
  also omits the uninstall contention probe because the foreground child
  could exit before the command acquires ownership. The final comparison
  checks that pre-existing runtime identities and durable SQLite bytes
  survived. SQLite's shared-memory index and a newly created host lock are
  normal runtime bookkeeping.

Use an ordinary macOS terminal under the intended non-root account.
Prepare sudo in that terminal with `sudo -v`. The runner uses cached
authorization through noninteractive sudo for installation and, in the
fresh scenario, guarded uninstallation. Build, planning, verification,
foreground host and client all run as the intended account. A missing or
expired credential blocks authorized execution.

#### Retaining and reusing the exact bundle

Use `--retain-in /absolute/path/to/artifacts` to compile into a new
retention directory, or combine it with `--bundle` to retain a verified
copy of an existing build. Supply an existing durable directory owned
and accessible by the intended account. It and its ancestors must meet
the production ownership, permissions, ACL and canonical-path rules.
The flow leaves source permissions, ownership and ACLs untouched.

For a new fresh run:

```bash
sudo -v
./rudra flow run macos-host-installation --scenario fresh-installation \
  --retain-in /absolute/path/to/artifacts --allow-system-changes
```

The report records the source under `artifact` and lists SHA-256 digests
by relative pathname under `artifact_fingerprints`. Directory entries
have null digests. A retained copy must match the input layout and file
digests, and each retention goes into a unique directory alongside older
artifacts. Keep the reported bundle intact. Dart builds from identical
source can contain different temporary snapshot paths, so source
equivalence requires the original compiled artifact.

For regression, use that recorded absolute path:

```bash
sudo -v
./rudra flow run macos-host-installation --scenario existing-installation \
  --bundle /absolute/path/to/artifacts/rudra-acceptance-XXXXXX/bundle/Rudra.app \
  --allow-system-changes
```

#### Stage evidence and process supervision

1. **Preflight** checks identity, native tools, existing resources,
   possible competing hosts, and source and authorization prerequisites.
2. **Build** compiles, checks or retains the source and confirms production
   help excludes development commands.
3. **Planning** runs production `host plan`, verifies the expected native
   responsibilities, and compares managed observations before and after.
4. **Installation** provisions a fresh runtime or verifies the existing
   resources, including the SQLite WAL header and native coordination.
5. **Idempotency** verifies the installed bundle against its source,
   repeats installation, and compares resource identities and contents.
6. **Relocated execution** starts the installed foreground host under
   the intended identity, confirms authenticated readiness, and uses
   `lsof` to confirm that it mapped the installed SQLite dylib.
7. **Contention** checks exit 75 for operations covered by the selected
   scenario, checks that managed shutdown refuses foreground execution,
   then verifies that the original child still answers.
8. **Shutdown** signals the owned child and checks its exit, endpoint
   disposal and release of both native locks.
9. **Removal** exercises guarded removal and reinstallation only in
   fresh acceptance. Shared resources, workflow data and real WAL and
   SHM files must survive.
10. **Repeatability** verifies the final installation and source hashes,
    including preservation of existing resources in regression.
11. **Managed lifecycle** runs only in fresh acceptance. It checks startup
    with the optional registration declined through closed stdin, repeated
    start and stop, explicit enable and repeated enable, refusal to disable
    while the host is active, and explicit disable and repeated disable
    after shutdown. It captures Service Management status and independently
    checks authenticated client availability.

Reports appear at `build/flows/macos-host-installation-*/report.json`.
A completed scenario exits 0. Runner or product failures exit 70.
Blocked, preview and incomplete runs exit 78. The report distinguishes
a required stage that was skipped, a stage never reached and a stage
outside the scenario.

The development-only macOS exec helper uses `setpgid` to give compiler
and build-hook descendants an owned group for timeout cleanup. `execv`
replaces the helper at the same PID so the runner can wait on and signal
the real foreground host. The helper applies `umask 0007` only for the
host child so SQLite recovery files retain group access. Ordinary short
probes can start directly. On timeout or interruption the runner requests
termination, escalates if necessary and bounds pipe disposal. Only
processes launched by the runner belong to this cleanup. Stop older
Rudra hosts that predate machine-wide coordination before acceptance.

Unit tests use isolated fixtures. Integration tests exercise native
interfaces and real processes with isolated paths. Native acceptance
exercises the compiled and relocated product, Directory Services, and
the production paths on macOS. Ordinary verification has no
administrator dependency. Real multi-user acceptance is tracked
separately.

#### Manual Epic 7 acceptance

Run the cases below in a disposable macOS VM or on a designated test
Mac with fresh local accounts. Save the OS build from `sw_vers`, the
flow JSON report, the signed bundle fingerprints, command exit statuses,
the public Service Management status, and authenticated client results.
Repeat the production cases on each supported macOS generation and
hardware architecture available for release testing. Preserve existing
accounts, app bundles, shared storage, and workflow data.

Use the retained signed AOT artifact from the native flow. In the
disposable account's graphical session set:

```bash
RUDRA='/Library/Application Support/Rudra.app/Contents/MacOS/rudra'
APP='/Library/Application Support/Rudra.app'
PLIST="$APP/Contents/Library/LaunchAgents/nl.ingeniousdev.rudra.host.login.plist"
LABEL='nl.ingeniousdev.rudra.host.login'
GUI="gui/$(id -u)"
PROBE="$(mktemp -d)"
```

Run `"$RUDRA" ls "$PROBE"` to check authenticated availability. With no
listener it returns 69. Use `"$RUDRA" _host-login status` in the fixture
to record the adapter's public Service Management observation. The
reported fields describe separate native and runtime conditions.

| Case | Procedure and expected result |
| --- | --- |
| Missing application and declined provisioning | Before the fresh run, invoke `host start` from the retained bundle and answer **n** to provisioning. Expect exit 69, no installed app, and no new private runtime or socket. `host login enable` from the retained bundle requires an installed app and must fail without provisioning. Then authorize the fresh flow from the fixture terminal with `sudo -v`. |
| Incompatible or partial bundle | With no host and using a VM snapshot of a disposable installation, move the installed login plist outside the fixture app. From the retained AOT bundle run `host verify --user "$(id -un)"`, `host start`, and `host login enable`. Each must fail without starting, registering, or replacing the damaged bundle. Restore the snapshot. Use a second valid signed AOT artifact with different contents for `host plan --user "$(id -un)" --bundle /absolute/path/to/other/Rudra.app`. Expect a blocked executable step and identical installed bytes. |
| Explorer delegation | Stop the fixture host and run `"$RUDRA" explore` in `"$PROBE"`. Confirm startup, decline automatic login if asked, and check that Explorer exits and the client probe succeeds. With the host stopped again, decline the Explorer prompt and confirm the client probe still returns 69. |
| Competing starts, external termination and stale socket | With login registration absent, issue two `"$RUDRA" host start </dev/null` commands concurrently. One host must own the lock and answer the client. A competing invocation may report operation contention or reuse authenticated readiness. Find the fixture's listener PID with `lsof -t -a -U "$(/usr/bin/printf '/Library/Application Support/Rudra/runtime/%s/rudra.sock' "$(id -u)")"` and verify the PID belongs to this fixture. Send it SIGKILL and check that the client fails and the socket remains. Explicit start must validate and replace the stale socket and recover the same workflow state. |
| Unresponsive or foreground host | Stop the managed fixture host and start `"$RUDRA" host start --foreground` in another terminal. Use the PID printed at readiness. Confirm `host stop` refuses and the client still answers. Send SIGSTOP to that PID and confirm managed start reports ownership without readiness and launches no competitor. Send SIGCONT, verify authenticated service resumes, then terminate from the foreground terminal. |
| Explicit login registration from idle | With the host stopped and automatic login absent, run `"$RUDRA" host login enable` twice. Expect `enabled` or an explicit approval message and `requires_approval`. Approve a pending request through System Settings. Registration can launch immediately. Observe the client separately and confirm at most one owner. If registration did not activate a listener, explicit start must still work. |
| System Settings | With an eligible registered fixture, switch Rudra off in **General → Login Items & Extensions**, record `requires_approval` and independently observe runtime. Run `host login enable` again and expect the approval message without a policy change. Switch it back on and expect `enabled`. Check authenticated availability separately in both states. |
| Native unload, bootout and override | With the test agent active, run `launchctl unload "$PLIST"`. On a separate repetition with the fixture agent active again, run `launchctl bootout "$GUI/$LABEL"`. Record native command exit codes and independently check the client after each accepted change. On the fixture only, run `launchctl disable "$GUI/$LABEL"`. Repeating Rudra login enable must leave the external restriction in place even if Service Management reports `enabled`. Explicit managed startup remains available. Restore the fixture override with `launchctl enable "$GUI/$LABEL"`. If the OS rejects a native operation, record it as unexecuted and exercise it on an OS version that accepts it. |
| External unregistration | Stop the fixture host and invoke `"$RUDRA" _host-login unregister` directly from its graphical session to apply the native change outside the public lifecycle command. Expect absence. Run `host login disable` and expect idempotent success, then verify the app and data still exist. |
| Real login and no restart on stop | With the macOS restriction restored and automatic login `enabled`, run `host stop` and probe the client repeatedly for at least 15 seconds. Expect 69 throughout and unchanged login status. Log out of the graphical session and log back in. Before running any start command, wait for the client probe to succeed. Stop and disable, log out and back in again, and confirm the client stays unavailable. |

#### Privileged and cross-user production acceptance

1. Run the authorized fresh flow from the disposable non-root account.
   Expect a complete report, an administrator-owned signed bundle, and
   an intact installation after reinstallation. Repeat using
   `existing-installation` with that exact retained source. Do not remove
   an existing runtime to satisfy the fresh scenario.
2. With no host running, provision two disposable local users by running
   `sudo -- "$RUDRA" host install --user <username>` for each. Start new
   login sessions so group membership is current. Keep a third account
   unprovisioned. As that account, confirm the shared database is
   unreadable, local client probing is unavailable, and foreground
   startup fails.
3. In both provisioned accounts run `host start </dev/null` and
   `ls "$PROBE"` against an account-owned probe directory. Create one
   workflow per account from distinct fixture directories with
   `workflow start`. Read the IDs from the two Explorers. Each user
   must see their own workflow. Both hosts must coexist and privileged
   install and uninstall attempts must return 75 while either host
   owns the machine coordination lease.
4. Configure login only in the first user's graphical session and stop
   both hosts. Keep that user logged in while an administrator runs
   `sudo -- "$RUDRA" host uninstall --user <first-user>` from a
   different account. Confirm that native unregistration succeeded for
   the intended user, only that user's private runtime was removed,
   and the shared app, database, recovery files, and second user's
   runtime remain. Reinstall the first user's resources, start both
   hosts and confirm that the original per-user workflow IDs are
   restored. Stop the fixture workflows and both hosts after recording
   the results.

### Running the macOS host

Managed and foreground invocations use the same provisioned resources.

Use the [native acceptance flow](#native-acceptance-flows) to verify
the compiled installer and lifecycle on a macOS machine.

For ordinary product operation, build with `./rudra build`. The
compiled CLI exposes `host plan`, `host install`, `host verify`, and
`host uninstall`. Supply `--user <username>` for installation, verification,
and per-user removal. Supply `--bundle <absolute-directory>` to plan a fresh
installation, install a bundle, or verify its contents against the
source. Installation and removal require administrator privileges.
The administrator must trust the executable bundle and the identities
controlling its source location.

Start the installed host under the intended non-root user identity:

```bash
umask 0007
"/Library/Application Support/Rudra.app/Contents/MacOS/rudra" \
  host start --foreground
```

Production host execution rejects the root effective identity.

Foreground startup uses the existing resources. Managed startup can
ask to provision missing resources with administrator authorization and
separately offer automatic login. Start waits for an authenticated state
response. Explorer can delegate confirmed local listener absence to the
same startup operation and then exits. SDK connections are passive.

```bash
./rudra host start
./rudra host login enable
./rudra host stop
./rudra host login disable
```

The compiled CLI exposes the same commands. Initial installation leaves
automatic login unconfigured and repeated installation preserves its setting.
Login enable requires compatible installed resources.
macOS can start the agent during registration. If approval is required,
approve Rudra in System Settings under General → Login Items & Extensions.
Service Management reports configuration and approval. Run a client request
to confirm authenticated host availability. Login disable confirms
unregistration and preserves installed resources. If it asks you to stop
the host, run `host stop` and retry. Stop preserves configuration and
leaves the host inactive until another explicit start or configured login.

When replacing a registered app or its login executable, unregister the old
agent before replacement and register the new bundle in the intended user's
graphical session. If `launchctl print gui/$(id -u)/nl.ingeniousdev.rudra.host.login`
shows a code-signing exit after replacement, check the unified log for
`Launch Constraint Violation`. macOS can retain a launch constraint tied to
the previous executable's code hash. With the installed bundle verified, stop
the host and use `host login disable` followed by `host login enable` to
refresh Rudra's registration. Confirm that the agent actually owns the
listener and answers an authenticated request.

The SDK owns the portable `HostServiceManager` contract. The macOS host
composition owns native identity, bundle resolution, administrator
provisioning and private entrypoint dispatch. The Objective-C dependency
and generated Service Management bindings belong to the host's macOS
login adapter. Its dependency build hook skips non-Apple targets before
compiler or SDK discovery.

Start the host after explicit administrator provisioning. Production
storage validation requires the dedicated local macOS group `rudra`
with the Directory Services display name `Rudra Authorized Users`.

The group must resolve consistently through the local Directory Services
node and native system group lookup. The storage directory's existing
group ownership does not independently establish authorization.

Use a local filesystem supporting SQLite WAL locking and shared memory.
Provision the following managed entries without extended ACLs.
Administrators control the ancestor directories of the layout.

Native shared storage provisioning requires canonical administrator-owned
ancestors without extended ACLs or non-owner write permissions.
Unsuitable ancestors block provisioning. Rudra does not change the
ownership, permissions or ACLs of system ancestor directories.

| Entry under `/Library/Application Support/Rudra` | Owner and group | Mode |
| --- | --- | --- |
| Application data directory | `root`, authorized Rudra group | `1770` |
| `rudra.sqlite` | `root`, authorized Rudra group | `0660` |
| `rudra.sqlite-wal` and `rudra.sqlite-shm` | Creating host or administrator, authorized Rudra group | `0660` |
| `runtime/` | `root`, authorized Rudra group | `0750` |
| `runtime/<uid>/` | Effective user identified by the numeric UID | `0700` |
| `runtime/<uid>/rudra.sock` | Effective user, created by the listener | `0600` |
| `runtime/<uid>/rudra.lock` | Effective user, created by ownership acquisition | `0600` |

The sticky bit on the data directory prevents group members from unlinking or
renaming administrator-owned entries such as the database and runtime parent.
The protected runtime parent prevents users from removing each other's private
directories. Runtime directories and the database must be real entries at the
configured paths. The database and lock must have a single hard link.

The native installer provisions a fresh SQLite file in WAL mode before
assigning its final ownership and permissions.

Production startup checks the existing journal mode.
The persistence adapter creates the application schema and its version together
on the first open. Historical frontend and standalone development databases
remain outside this layout.

The native shared storage installer creates fresh SQLite databases inside
private staging directories on the destination filesystem. SQLite
initialization establishes WAL mode without initializing Rudra's
application schema.

New databases are published without replacing existing destinations.
Existing databases are inspected through their SQLite file headers,
without opening SQLite connections or modifying workflow persistence.

A valid WAL-format header does not establish database integrity or
application schema compatibility. Runtime persistence retains
responsibility for recovery and schema validation.

Existing incompatible storage resources block provisioning rather than
being automatically repaired.

Shared storage, the database and existing SQLite auxiliary files are
retained during ordinary uninstallation.

Private runtime provisioning establishes the numeric UID directory
for the explicitly resolved intended operating-system user.

The administrator initially creates the directory with private
permissions and transfers ownership to the intended user after
validating the newly established resource.

The installer, host ownership provider and native Unix transport
share private runtime directory validation requirements.

Installation does not create host ownership locks or communication
endpoints. Those resources remain owned by their runtime capabilities.

Private runtime removal requires exclusive machine-wide installation
ownership and administrator authorization.

An existing host ownership lock must be validated and acquired
exclusively before removal. Empty runtime directories and directories
containing only an inactive validated ownership lock can be removed.

Unexpected directory contents, existing socket entries, unsafe
resources and active ownership block removal.

Runtime removal never recursively deletes directories and does not
modify other users' runtime directories or shared persistence.

#### Filesystem access setup

The first interactive start of an installed host or first scan of the user's
entire home offers Full Disk Access setup. Continuing with existing access
uses the normal scan and coverage reporting. An interactive scan defers
traversal if the user chooses setup. The command can be run again after the
grant and host restart. The offer is recorded once under the user's
`~/Library` directory. The preference records presentation of the offer
independently of access decisions recorded by macOS.

After installation, run the following command as the intended host user.
It opens the Full Disk Access pane, including after a previous offer. With
redirected input or output, it prints the steps for manual setup.

    ./rudra host access

In **System Settings → Privacy & Security → Full Disk Access**, add or
enable the installed `/Library/Application Support/Rudra.app`. Restart an
already running host after changing the setting. The CLI reports a setup
hint when the local scan or Explorer observes a permission denial. Local
filesystem permissions and other platform policies can still limit coverage.
Login startup and redirected scans skip the interactive offer.

To verify a release on a disposable macOS account, check the installed,
signed bundle with both startup paths. With login unregistered, use
`host start` from a frontend whose Full Disk Access is off. Enable access
for the installed Rudra app, restart the host and verify a listing such as
`./rudra ls "$HOME/Library/Mail"`. Correlate that request with
`kTCCServiceSystemPolicyAllFiles` in the macOS debug log and confirm that
the subject is `nl.ingeniousdev.rudra`. Repeat with an agent-started host
after login. Compare the same scan scope with access declined, granted,
and revoked, and repeat with an updated build signed under the same
identity to verify upgrade behavior.
[Apple’s filesystem permissions guide](https://developer.apple.com/forums/thread/678819)

#### Machine-wide installation coordination

Production host execution acquires shared machine-wide coordination
before acquiring exclusive per-user host ownership.

Native installation and uninstallation acquire exclusive machine-wide
coordination before portable preflight, resource mutation and final
verification.

The persistent native coordination file is located at:

    /private/var/db/rudra-install.lock

The file is administrator-owned and uses POSIX 0644 permissions. It
survives per-user removal and host termination. Machine removal retires
it only after all resource changes and verification have finished.

Explicit first-use mutation may establish the coordination file before
managed-resource preflight. Read-only planning and verification do not
establish missing coordination resources.

The host retains both ownership scopes until application, communication
and persistence disposal have been confirmed.

Unconfirmed disposal retains ownership until process termination.

Machine-wide coordination is advisory and protects participating Rudra
processes. Before migrating an existing installation, stop every host
running a version that predates machine-wide coordination.

Installation contention returns the temporary host conflict exit
status 75.

#### Removing Rudra

Use a trusted copy of the development launcher or compiled CLI outside
the installed app when removing the whole machine installation. Keep the
affected macOS accounts logged in to graphical sessions and stop all
Rudra hosts first. Use `host stop` for managed hosts and end foreground
hosts from their terminals. Active hosts and concurrent installers block
removal with exit status 75.

Run the read-only plan from the checkout with the desired scope. Use
an administrator shell if the plan cannot inspect other accounts.

```bash
./rudra host plan --uninstall --user "$intended_user"
./rudra host plan --uninstall --all
./rudra host plan --uninstall --all --purge
```

Execute the matching command with administrator authorization. Use a
sudo environment that can resolve the checkout's Dart SDK, or use the
absolute path to the trusted compiled CLI.

```bash
sudo -- ./rudra host uninstall --user "$intended_user"
sudo -- ./rudra host uninstall --all
sudo -- ./rudra host uninstall --all --purge
```

- **Per-user.** Removes the user's native login registration, private
  runtime, inactive execution lock, abandoned Rudra socket, and service
  operation lock. Other users' resources and the app remain. Group
  membership still authorizes access to retained workflow history, so a
  reinstalled user can resume access to that history.
- **Machine-wide.** Unregisters login for affected accounts before retiring
  `/Library/Application Support/Rudra.app`, including its executable,
  libraries and agent definition. Removes all identified private runtimes,
  the runtime parent and the service and installation locks. The result
  names the retained SQLite database and any WAL and SHM files, their
  protected storage directory and authorization group, and the root-owned
  `Rudra.app.removed` confirmation beside the former app. That confirmation
  allows a later purge to verify prior native unregistration without
  the app. A new bundle publication invalidates it.
- **Purge.** Requests affirmative confirmation before acquiring ownership
  or deleting workflow history. It removes the remaining managed SQLite
  files, data directory, authorization group and memberships, and native
  confirmation. A successful result inventories the known resources.
  Home directories, source checkouts and retained builds stay in place.

Discovery combines the dedicated group's native membership record,
protected runtime UID entries, and known lock and legacy paths in local
account homes. Native status comes from the signed app through
`SMAppService` in the affected user's session. A permission change in
System Settings or a manually unloaded agent can still be registered.
If an affected session is unavailable, log the user in and retry. If
the app is missing or damaged and Rudra has no prior confirmation,
restore the trusted bundle at its installed path. A legacy plist
requires separate manual retirement with verified ownership. A
standalone legacy job whose file was removed externally cannot be
identified from the file or label alone.

Removal preflights every contribution and revalidates each resource
before mutation. Unexpected entries block removal. An interrupted install
can leave private staging. Review the reported staging path before
deciding how to recover it. If an operation fails after preflight, completed
steps remain applied, the CLI reports the failed and pending steps, and the
same command can be retried after resolving the blocker. Exclusive
installation ownership excludes cooperating processes. A process using
an older service lock acquisition order can still block retirement of its
held lock. Stop older Rudra processes before removal.

macOS may continue to display a historical Login Items record after
native unregistration. macOS owns and eventually cleans up that record.
[Apple Service Management installer guidance](https://developer.apple.com/documentation/ServiceManagement/updating-your-app-package-installer-to-use-the-new-service-management-api)

#### Disposable machine removal acceptance

Run this scenario on a disposable macOS VM from a logged-in test account.
Use a trusted retained build outside the installed app and its data
directory. The runner requires an empty initial Rudra inventory and
administrator authorization. It exercises declined purge, preserved
database and recovery bytes after machine-wide removal, complete purge,
repetition, fresh installation and final purge. It writes process
outcomes and the final absence checks to `build/flows/`.

```bash
sudo -v
./rudra flow run macos-host-installation --scenario machine-removal \
  --allow-system-changes --bundle /absolute/path/to/Rudra.app
```

For cross-user acceptance on the disposable VM, provision two local test
accounts and create distinct test workflows using the steps above. Keep
both accounts logged in, enable login for one account, stop both hosts,
and confirm per-user removal leaves the second account ready to
reinstall or start with its original workflow. Reprovision the first
account, confirm that logged-out users block unregistration with a
per-account diagnostic, and rerun after logging them in. Run machine
removal, compare the SQLite files to the pre-removal inventory, and
confirm neither account retains a runtime or service lock. Run
confirmed purge and a final `host plan --uninstall --all --purge` from the
retained CLI. Verify the app, shared storage, runtimes, group and all
known coordination files are absent.

Any preprovisioned WAL or SHM files must have the shared group and mode.
SQLite creates absent auxiliary files on access using the database's permissions.
Use an inherited process umask such as `0007` that preserves the group access
needed when those files are created. The application retains WAL and SHM on
connection close so a different account does not need to unlink another user's
files in the sticky directory. Normal automatic checkpoints continue. Preserve
the WAL alongside the database for recovery. Any offline maintenance of these
files requires all hosts to be stopped and the database to be checkpointed first.
[SQLite WAL](https://sqlite.org/wal.html) · [SQLite Unix file handling](https://sqlite.org/sqlar/doc/trunk/sqlite3.c)

Run `./rudra`, `./rudra ls`, `./rudra explore`, or the workflow commands from
another terminal under the same user. Submit workflow Start with
`./rudra workflow start` after the host is ready. Each invocation connects to
`runtime/<uid>/rudra.sock` and closes its SDK after the command finishes.
An unavailable host produces a diagnostic and exit 69. A competing host exits
75. An existing workflow can cause Start to exit 73. The lock file remains
after shutdown and the kernel releases the held lock at process termination.

#### SDK connectivity

```dart
final sdk = RudraSdk();
try {
  await sdk.connect();
  final listing = await sdk.filesystem.list(directory: TargetPath('/workspace'));
  print(listing.entries.length);
} finally {
  await sdk.close();
}
```

To connect to an isolated or explicitly configured host, pass the matching
socket path in an owned, canonical private directory.

```dart
await sdk.connect(const ConnectionParams(
  transport: MacOsUnixTransport(socket_path: '/private/tmp/fixture/rudra.sock'),
));
```

Filesystem target identity comes from the connected host. A directory listing
reports `listing.target_id`, and workflow identity retains the target selected
by the host at Start. Neither connection establishment nor application
requests require supplying a client-side target identifier.

Use `sdk.observe_state()` for reactive application views over one
authoritative composite. Use `sdk.read_state()` for an explicit fresh query.
The host revalidates workflow state on the same reconciliation lane and
reads the accepted composite from publication. A frontend listener may
skip intermediate revisions when paused or slow and resumes at the
latest available snapshot. Reconnect before creating a fresh observation
after a connectivity failure.

Trusted host composition can enable a registered endpoint while preserving the
machine-wide database and effective-user ownership.

```dart
await run_local_host(
  on_ready: (owner, workflow) => print('Ready for $owner'),
  transport_configuration: TransportConfiguration.enabled([
    MacOsUnixTransport.endpoint(socket_path: '/private/tmp/fixture/rudra.sock'),
  ]),
);
```

A `TransportRegistry` describes available factories. The standard registry
uses `TransportRegistry([MacOsUnixTransport.registration])`. Registering an
implementation leaves it inactive. Native policy enables the local default,
and an explicit configuration supplies the complete enabled listener list.
Communication resolves the list before binding and rolls back previously bound
endpoints if a bind fails. Isolated composition can substitute a registry
or, when testing a separate subsystem implementation, a communication factory.

`sdk.reconnect()` reuses the last selection after confirmed disposal. Passing
new `ConnectionParams` replaces the selection. Empty `ConnectionParams()`
restores native connectivity. Application requests are never implicitly
repeated.

The ownership lock and socket directory require the effective UID, an exact
private mode, canonical paths and plain POSIX permissions. Storage validates
the provisioned owner, authorized group, file type, mode, link count and ACL
with Darwin metadata. Storage retains the system `id -G` tool for the macOS
Directory Services group list, which uses an Apple private enumeration API
and can include groups outside the POSIX process group array. [Apple id source](https://raw.githubusercontent.com/apple-oss-distributions/shell_cmds/main/id/id.c)

The Unix
transport uses `chmod` to apply the socket mode in the already-private
directory and checks the command's exit status.

The native process tests use isolated paths. Multi-user permission verification
requires two distinct macOS accounts in the authorized group and a separately
provisioned test layout. Verify concurrent access, owned workflow restoration and
WAL/SHM recreation under both accounts before the native multi-user gate is
closed. Managed provisioning and launchd integration belong to 7E.


## 4. Naming Conventions

### 4.1 Types

Use PascalCase for:

- Classes.
- Interfaces.
- Enums.
- Extensions.
- Type aliases.

Examples:

    TargetInspector
    FilesystemEntry
    CleanupPlan
    InspectionSession
    RudraExitCode

### 4.2 Variables and functions

Use snake_case for:

- Local variables.
- Parameters.
- Fields.
- Functions.
- Methods.

Examples:

    root_path
    session_id
    allocated_size_bytes
    inspect_directory()
    validate_cleanup_plan()
    resume_session()

Private declarations retain Dart's leading underscore convention:

    _active_session
    _validate_candidate()

### 4.3 Enum values

Use lowerCamelCase for enum constants where required by Dart's analyzer conventions.

Examples:

    FilesystemEntryKind.regularFile
    FilesystemEntryKind.symbolicLink
    TargetInspectionErrorCode.permissionDenied

Do not disable standard analyzer rules to enforce a conflicting naming convention.

### 4.4 Files and directories

Use snake_case for Dart source filenames.

Examples:

    filesystem_entry.dart
    target_inspector.dart
    cleanup_plan.dart
    inspection_session.dart

Test filenames should end in `_test.dart`.

## 5. Code Quality

### 5.1 Explicit behavior

Code must express its intent clearly.

Avoid hidden side effects.

Constructors should establish valid object state, not initiate filesystem cleanup or other destructive actions.

### 5.2 Strong typing

Prefer explicit domain types over loosely structured maps or arbitrary strings.

Use typed enums and exceptions for decisions that affect application behavior.

Do not require consumers to parse human-readable error messages.

### 5.3 Immutability

Prefer immutable domain value objects and snapshots.

Defensively copy mutable collections supplied to immutable objects.

Do not expose mutable internal state unintentionally.

### 5.4 Validation

Enforce domain invariants at the appropriate boundary.

Validation that must hold in production must not rely solely on Dart assertions.

Invalid input should produce a clearly documented failure.

For domains with multiple independent validation rules, use explicit immutable
validator composition. Each rule returns structured validation issues rather
than throwing for ordinary invalid input. Aggregate issues in registration
order and enforce mandatory validation at the domain boundary. Do not make
mandatory rules replaceable by arbitrary callers. Validators must tolerate
invalid candidate values without assuming another validator has executed.
Checks with invalid or unavailable prerequisites must avoid misleading
secondary diagnostics. Unexpected validator execution failures propagate.

The SDK `ValidatorRegistry<T>`, `ValidationIssue`, `ValidationResult` and
`ValidationException` provide this capability. Presentation, localization
and user remediation are independent responsibilities.

### 5.5 Nullable values

Use nullable types when information may genuinely be unavailable.

Never represent unknown filesystem information with fabricated defaults.

In particular:

- Unknown size is not zero.
- Unknown permissions are not denied permissions.
- Missing identity is not a path-derived identity.
- Unknown capability support is not unsupported.
- Incomplete enumeration is not an empty directory.

### 5.6 Error handling

Use typed error categories where meaningful.

Preserve useful diagnostic context without coupling higher layers to native implementation details.

Do not silently swallow errors.

Do not convert failures into successful empty results.

### 5.7 Asynchronous operations

Document asynchronous behavior, including:

- Stream lifecycle.
- Cancellation.
- Error propagation.
- Partial results.
- Resource cleanup.
- Ordering guarantees.

Do not promise atomic filesystem observations when the underlying filesystem cannot provide them.

### 5.8 Constants

Avoid unexplained magic numbers.

Use named constants for meaningful limits and domain thresholds.

Comments should explain why a value exists, not merely repeat the code.

### 5.9 Comments

Place comments above complex logic.

Prefer comments explaining invariants, assumptions, consequences, and non-obvious decisions.

Avoid comments that merely restate simple expressions.

Extract cohesive, semantically named private methods and side-effect-free
predicates when compound conditions or orchestration obscure behavior.
Use pure functions for calculations and independent decisions when their
inputs can be supplied explicitly. Explain why non-obvious conditions exist,
their assumptions and the consequences of ignoring them. For asynchronous
scheduling, explain admission, coalescing, lifecycle rechecks and disposal
ordering.

## 6. Documentation Standards

Thorough documentation is mandatory for generated and manually written Rudra code.

Documentation is part of implementation, not optional follow-up work.

### 6.1 Public API documentation

Every public type must include DartDoc describing:

- Purpose.
- Responsibility.
- Important invariants.
- Relevant limitations.

Public constructors, methods, fields, and functions must be documented.

Use DartDoc symbol references such as `[ValidationException]` and
`[ArgumentError]` for resolvable types, members and exception contracts.
Import referenced symbols when necessary, including documentation-only
imports that are recognized by static analysis. Do not add unnecessary
imports for symbols already in scope or invent references that cannot resolve.

Property documentation must explain applicable units, supported values or
ranges, default semantics, the consequences of changing values and relevant
relationships to other properties. Document rejected values and error
contracts. Use annotated ASCII diagrams, variable comparisons or sequence
diagrams when non-obvious calculations, layout, state transitions or
asynchronous behavior benefit from a visual explanation. Diagrams and
expected results must agree with the implementation.

#### Usage examples

Give each hand-written public Dart class a short example that shows how to use,
compose, or implement it. Add method and property examples when they clarify
specific behavior. Document enums through their purpose, value meanings, and
shared behavior. Put examples that use enum values on the operation or type
that consumes them.

Start a DartDoc example section with `Example:` immediately followed by a
fenced `dart` or `sh` block. Leave a blank DartDoc line before the label and
put prerequisites above it. Use a short sentence to introduce any subsequent
snippet in the section. Keep contract explanations and illustrative prose in
the main description.

Show the call being documented and the smallest amount of initialization
needed to understand it. Use real constructors or factory calls with simple
values. Reserve imports, `main()`, and full application setup for runnable
source files.

Initialize the values used by the example inside the block. Use a short
fixture or the API that produces the value. For a live session, configured
adapter, or other caller-owned dependency, name the dependency and where the
caller obtains it. Show resource cleanup when the example acquires a resource.

Use assertions to demonstrate significant properties. Add `// returns:`
when a call returns an object whose type is unclear from the expression.
For awaited calls, give the resolved type or value. Use `// prints:` for
useful output and `// throws:` for a demonstrated failure. For
environment-dependent output, explain what the reader will see. Show useful
data from returned objects, such as an ID or a count.
Choose inputs that exercise the behavior the example describes. When a
subscription demonstrates delivery, await a value before cancelling it.

A renderer example shows how to create the view model and the renderer.

```dart
final view_model = const AboutPresenter().present(product_name: 'Rudra');
final renderer = BareAboutRenderer(output: stdout);
renderer.render(view_model);
```

### 6.2 Constructor documentation

Constructors must explain:

- Required and optional arguments.
- Validation performed.
- Invalid input behavior.
- Relevant exceptions.
- Important state guarantees.

### 6.3 Method documentation

Public methods must explain:

- Their purpose.
- Input requirements.
- Return values.
- Side effects.
- Error contracts.
- Asynchronous behavior.
- Relevant safety guarantees.

Start each parameter description on its own DartDoc line using `[parameter]`.
Wrap longer descriptions below that line.

Use the usage example convention in section 6.1 when a method benefits from
showing a call.

### 6.4 Interface documentation

Interfaces must document both method signatures and expected behavior.

A method's contract should clarify what implementations are required to guarantee.

For filesystem interfaces, document:

- Symbolic-link behavior.
- Enumeration scope.
- Error propagation.
- Cancellation behavior.
- Metadata limitations.
- Ownership of recursive traversal.

### 6.5 Domain-state documentation

Stateful domain models must describe:

- Valid states.
- Permitted transitions.
- Forbidden transitions.
- Persistence requirements.
- Recovery behavior.
- Conditions that invalidate prior decisions.

### 6.6 Safety documentation

Any code involved in cleanup planning, validation, authorization, or execution must document its safety invariants.

Code must explain what it guarantees and what it cannot guarantee.

Unsupported guarantees must never be implied.

### 6.7 Architectural documentation

Update `docs/ARCHITECTURE.md` when an implementation changes an established architectural rule.

Create or amend an ADR when a significant design choice is made.

Do not silently diverge from the architectural baseline.

## 7. Dependency Boundaries

### 7.1 CLI

The CLI owns user interaction, command composition, and presentation.

It must not own filesystem safety policy.

It must not independently authorize cleanup execution.

### 7.2 SDK

The SDK owns application and domain behavior.

It must remain independent of CLI and Flutter presentation.

The SDK must not depend directly on SQLite or concrete operating-system adapters.

### 7.3 Target contracts

Target contracts must remain platform-independent.

Do not introduce native filesystem implementation dependencies into the contracts package.

### 7.4 Platform adapters

Platform adapters translate native functionality into the established contracts.

They must not independently decide which files should be removed.

### 7.5 Persistence

Persistence implementations store and retrieve state.

They must not replace domain-level lifecycle or authorization rules.

### 7.6 Composition

Application composition connects interfaces to concrete implementations.

Dependencies must flow toward platform-independent contracts and domain logic.

## 8. Testing Standards

All meaningful behavior requires automated tests.

### 8.1 Unit tests

Unit tests should verify:

- Normal behavior.
- Invalid inputs.
- Boundary values.
- Error conditions.
- Null and unknown states.
- Domain invariants.
- State transitions.

### 8.2 Contract tests

Contract tests must verify expected interface behavior independently of implementation details.

Examples include:

- Valid filesystem entry types.
- Missing path errors.
- Symbolic-link handling.
- Directory enumeration.
- Capabilities.
- Identity semantics.
- Stream failures.

### 8.3 Adapter conformance tests

Concrete adapters must satisfy shared conformance tests.

The existence of passing in-memory fixture tests is not sufficient to establish native adapter correctness.

Native implementations require separate integration tests.

### 8.4 Platform integration tests

Platform tests should cover:

- Real filesystem metadata.
- Native error translation.
- Permission failures.
- Symbolic links.
- Filesystem identities.
- Directory enumeration.
- Cancellation and resource cleanup.
- Relevant race conditions.

Tests must use controlled temporary fixtures.

### 8.5 SDK tests

SDK tests must cover inspection orchestration, aggregation, planning, session behavior, and safety policy independently of the UI.

Prefer deterministic fake adapters for domain-state tests.

### 8.6 Test output isolation

Successful automated tests must keep application-generated output out of the
test runner's console. Inject separate presentation and diagnostic sinks and
assert captured content whenever it is part of the behavior under test.

```dart
test('root help lists the about command', () async {
  final output = StringBuffer();
  final errors = StringBuffer();
  final cli = compose_cli(output: output, error_output: errors);
  final status = await cli.run(['--help']);

  expect(status, 0, reason: '$output$errors');
  expect(output.toString(), contains('  about '));
  expect(errors.toString(), isEmpty);
});
```

Capture subprocess stdout and stderr. Drain both streams concurrently for
running children and retain relevant output for failure diagnostics. Include
it in an assertion reason or report it with `printOnFailure`. Unexpected
errors and actionable warnings must remain visible or cause an informative
failure. Keep test runner progress and top-level verification reporting
visible, including package summaries and `Production build verified` when a
development command verifies an actual production build.

## 9. Persistent Session Testing

The session lifecycle is a safety-sensitive part of Rudra.

It requires explicit testing.

### 9.1 Single-session enforcement

Verify that:

- A user can create a session when none is unfinished.
- An unfinished session prevents creation of another.
- The original root remains immutable.
- The user is offered continuation or cancellation.
- Continuing restores the original root.
- Cancellation does not modify inspected filesystem content.
- A new session can be created after explicit cancellation.

### 9.2 Resume behavior

Verify that a session can restore:

- Its original root.
- Wizard progress.
- Current navigation position.
- Marked candidates.
- Plan revisions.
- Relevant prior decisions.

Old inspection results must not automatically be treated as current.

### 9.3 Concurrent invocations

Test attempts to open or mutate the same session from multiple processes or coordinators.

Persistent constraints must prevent contradictory session states.

Crash and stale-lock scenarios must be tested.

### 9.4 Terminal states

Completed and cancelled sessions must not silently return to an active state.

An interrupted execution requires separate reconciliation.

## 10. Dry-Run Wizard Testing

The wizard must remain read-only throughout exploration and marking.

Tests must prove that:

- Directory navigation performs no cleanup.
- Entry inspection performs no cleanup.
- Marking a candidate performs no cleanup.
- Unmarking a candidate performs no cleanup.
- Saving a session performs no cleanup.
- Resuming a session performs no cleanup.
- Cancelling a session performs no cleanup.
- Generating a cleanup preview performs no cleanup.

These guarantees should be checked through explicit fake execution boundaries or other reliable instrumentation.

A test that merely assumes no mutation occurred is insufficient.

### 10.1 Global cleanup list

Test:

- Adding candidates.
- Removing candidates.
- Revisiting selections.
- Overlapping directory and child selections.
- Duplicate selection handling.
- Plan revision changes.
- Plan persistence.
- Accurate representation of incomplete inspections.

## 11. Cleanup Safety Testing

Cleanup behavior is subject to stricter standards than ordinary filesystem inspection.

### 11.1 No implicit authorization

Tests must prove that no destructive operation can occur because a candidate was merely marked.

Authorization requires a separately confirmed complete plan.

### 11.2 Baseline observations

Candidate state must be compared against appropriate saved observations.

Tests must cover:

- Unchanged entries.
- Changed filesystem identities.
- Replaced files at the same path.
- Modified files.
- Changed entry types.
- Changed symbolic links.
- Missing entries.
- Inaccessible entries.
- Added directory children.
- Removed directory children.
- Incomplete subtree observations.
- Unavailable verification capabilities.

### 11.3 Global preflight

No cleanup operation may begin when any candidate has an unresolved validation failure.

Tests must verify that failure of one candidate blocks execution of the entire plan before the first destructive operation.

### 11.4 Reapproval

When a candidate changes:

1. Previous approval becomes invalid.
2. The changed candidate requires renewed review.
3. A revised plan is produced.
4. The complete plan requires renewed confirmation.

Tests must verify that approval of an older plan revision cannot authorize a newer revision.

### 11.5 Runtime validation

Successful preflight must not be treated as permanent authorization.

Tests must simulate changes occurring after preflight but before a destructive operation.

The executor must refuse operations that cannot be safely validated at the operation boundary.

### 11.6 Partial execution

Tests must account for cleanup processes that stop after some operations have succeeded.

Execution records must distinguish:

- Completed operations.
- Failed operations.
- Skipped operations.
- Unattempted operations.
- Interrupted operations.

Partial execution must never be represented as complete success.

### 11.7 Interrupted execution

An interrupted execution must not resume automatically.

Recovery requires reconciliation, fresh validation, and renewed user authorization before additional destructive work.

## 12. Destructive Test Isolation

Future tests involving filesystem mutation must run only against controlled disposable fixtures.

Never run cleanup integration tests against:

- A developer's home directory.
- Real application support directories.
- Actual user caches.
- Production data.
- Arbitrary paths supplied through the environment.
- Unverified external volumes.

Test fixtures must be created deliberately and must have clearly defined ownership.

Cleanup tests must never infer that a directory is disposable merely because its path contains `tmp` or `cache`.

### 12.1 Failure injection

Use deterministic failure injection where possible.

Relevant cases include:

- Permission denial.
- Object replacement.
- Symbolic-link replacement.
- Missing files.
- Changed directory membership.
- Persistence failure.
- Interrupted execution.
- Failed individual operations.
- Unavailable platform safeguards.

### 12.2 Destructive test authorization

Tests must not accidentally invoke production cleanup against real user data.

The test execution mechanism must enforce fixture boundaries independently of the data being tested.

## 13. Persistence Development Standards

SQLite persistence must remain an implementation of explicit domain persistence contracts.

### 13.1 Transactions

Use transactions for logically atomic state changes.

Session transitions and their associated audit events must remain consistent.

### 13.2 Migrations

Schema changes must be versioned and documented.

Migrations must not silently discard unfinished sessions, cleanup selections, or audit evidence.

### 13.3 State integrity

Persisted state must distinguish:

- Session state.
- Wizard navigation.
- Selected candidates.
- Inspection baselines.
- Plan revisions.
- Approval records.
- Execution outcomes.

A persisted selection must never be interpreted as an execution authorization.

### 13.4 Recovery

Crash recovery must not guess that cleanup succeeded.

Unresolved operations require explicit reconciliation.

Do not automatically continue destructive work from a saved checkpoint.

### 13.5 Concurrency

Persistence must enforce one unfinished session per Rudra user profile.

Process-level coordination and durable session uniqueness must be tested independently.


### 13.6 Audit records

Audit events should capture relevant state transitions and outcomes.

Recorded success must correspond to observed success.

User intent, approval, attempts, and results must not overwrite one another semantically.

## 14. Error Handling Standards

### 14.1 Typed errors

Use appropriate domain and inspection error types.

For target inspection, use `TargetInspectionException` and the corresponding typed error codes.

### 14.2 Preserve failures

Do not turn an exception into an empty collection, null value, or successful result unless the contract explicitly defines that behavior.

### 14.3 Partial results

Partial observations must be distinguishable from complete observations.

The SDK decides whether partial results may be retained for presentation.

Partial scan results must never be used as proof that a cleanup target is unchanged.

### 14.4 Diagnostic safety

Do not expose sensitive native error details unnecessarily.

Diagnostic output should contain enough information to identify the failure without leaking unrelated filesystem information.

### 14.5 Failure ownership

The target adapter reports native observation failures.

The SDK determines domain consequences.

The CLI presents the outcome and translates application results into exit codes.

## 15. Performance Standards

Performance improvements must not weaken safety guarantees.

### 15.1 Lazy enumeration

Prefer streaming directory enumeration over loading an entire directory into memory when practical.

### 15.2 Controlled traversal

The SDK should control traversal depth, concurrency, cancellation, and resource usage.

Do not introduce unbounded filesystem traversal parallelism.

### 15.3 Aggregation

Storage aggregation must account for duplicate filesystem identities and incomplete observations where supported.

Do not advertise inaccurate storage reclamation estimates.

### 15.4 Caching

Cached metadata is an observation, not a permanent fact.

Cached observations must not bypass required cleanup revalidation.

### 15.5 Cancellation

Cancellation must release resources and leave persistent state consistent.

Cancelling inspection must not trigger cleanup.

Cancelling execution requires explicitly defined execution behavior.

## 16. Security and Safety Review

Any feature involving filesystem traversal, persistence, cleanup authorization, or execution requires a safety review.

The review should consider:

- Path traversal.
- Relative and absolute paths.
- Symbolic-link behavior.
- Intermediate path components.
- Mount boundaries.
- Filesystem identity reuse.
- Time-of-check/time-of-use races.
- Permission failures.
- Untrusted or malformed metadata.
- Stale persisted state.
- Concurrent processes.
- Incomplete scans.
- Partial execution.
- User confirmation boundaries.

The existence of a user confirmation prompt is not a substitute for technical safety enforcement.

The implementation must validate that the approved object is the object being acted upon.

## 17. Architectural Decision Records

Significant design choices must be documented in:

`docs/decisions/`

Each ADR should contain:

1. Title.
2. Status.
3. Context.
4. Decision.
5. Alternatives considered.
6. Consequences.
7. Relevant verification requirements.

An accepted ADR must not be silently contradicted by implementation changes.

Current architectural subjects requiring explicit decisions include:

- Modular CLI composition.
- Persistent single-session lifecycle.
- Stateful dry-run cleanup planning.
- Cleanup approval and revalidation.
- Mount-boundary enforcement.
- Safe platform-specific execution.
- Interrupted-execution recovery.

Existing ADRs must be preserved rather than replaced by unrelated new decisions.

## 18. Development Workflow

Each implementation block should follow this sequence.

### Step 1 — Establish context

Review the relevant architecture, existing code, contracts, and ADRs.

Identify the exact change required.

### Step 2 — Discuss design

Explain:

- The responsibility being introduced.
- Which package owns it.
- Which dependencies it requires.
- The invariants it must enforce.
- Alternatives where they materially affect correctness.

Do not prematurely implement unrelated capabilities.

### Step 3 — Implement incrementally

Provide code file by file.

Preserve existing working implementations.

Use focused changes.

### Step 4 — Document

Add complete DartDoc for new public APIs.

Update relevant documentation for behavior changes.

Document error contracts and safety guarantees.

### Step 5 — Test

Add tests for new behavior, invalid inputs, and failure conditions.

Safety-sensitive features require negative tests proving that prohibited actions do not occur.

### Step 6 — Format

Run:

    ./rudra format

### Step 7 — Verify

Run targeted verification covering the changed functionality and
its affected consumers. Run `./rudra check` for epic closure or
when a foundational change warrants full workspace verification.

All applicable checks must pass. Record the verification scope
and any checks that could not be executed.

### Step 8 — Review

Confirm that:

- The implementation matches the architectural design.
- Tests validate meaningful behavior.
- No unrelated implementation changed.
- No platform dependency leaked into core packages.
- Safety invariants remain intact.
- Documentation matches the implementation.

### Step 9 — Commit

Commit only after successful verification and review.

Use a meaningful commit message identifying the completed block or feature.

Do not commit generated binaries, caches, or unrelated artifacts.

## 19. Definition of Done

An implementation block is complete only when:

- The intended behavior is implemented.
- Architectural boundaries are respected.
- Existing working functionality is preserved.
- Public APIs are documented.
- Relevant automated tests exist.
- Negative and failure cases are covered.
- Code is formatted.
- Applicable static analysis passes.
- Targeted verification passes for changed functionality and affected consumers.
- Full workspace verification passes when required by section 3.5.
- No unresolved safety regression remains.
- Any necessary architectural documentation is updated.

For safety-critical features, successful tests must demonstrate that prohibited operations cannot occur.

If a known safety requirement is not yet enforceable, the feature must remain non-executable or explicitly deferred.


## 20. Current Development Baseline

Epic 7D.2.1 consolidates the reusable host in `packages/host`. The native
inspection adapter lives in `packages/targets/inspection`; portable target
contracts remain in `packages/targets/contracts`. The SDK owns portable
application execution and Communication owns transport and session execution.
The CLI executable in `apps/cli/bin` handles native host entrypoints and
delegates public commands to `compose_cli()`. The composition root selects
features for the build profile and owns invocation dependencies and the SDK
lifetime. Each feature chooses
its controller, presentation and callbacks. Explorer receives the workflow
feature's actions and refreshes state explicitly.

Run `dart pub get`, `./rudra verify all`, `./rudra build` and
`git diff --check` after coordinated package and protocol changes. The build
places the production macOS executable in the app's `Contents/MacOS`
directory and its SQLite library in `Contents/lib`. The Epic 7 implementation
record tracks the verification evidence and the remaining acceptance gates.

## 21. Non-Negotiable Development Rules

The following rules apply to all future Rudra contributions:

1. Never introduce autonomous destructive cleanup.
2. Never make the inspection wizard destructive.
3. Never interpret marking as execution approval.
4. Never bypass the final cleanup-plan confirmation.
5. Never execute a stale or unverifiable cleanup plan.
6. Never silently accept replacement filesystem objects.
7. Never allow new directory contents to inherit old approval.
8. Never automatically restart interrupted destructive work.
9. Never replace working code without a justified reason.
10. Never omit required tests or public API documentation.
11. Never allow platform-specific logic to leak into the core contracts.
12. Never conceal incomplete inspection or partial execution.
13. Never sacrifice filesystem safety for convenience or performance.

These requirements take precedence over implementation shortcuts.
