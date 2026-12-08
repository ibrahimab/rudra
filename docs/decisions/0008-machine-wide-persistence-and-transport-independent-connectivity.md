# ADR 0008 — Machine-Wide Persistence and Transport-Independent Connectivity

**Status:** Accepted  
**Date:** 26 November 2026  
**Related:** ADR 0004, ADR 0006, ADR 0007  
**Implementation:** Epic 7D.1.4, 7D.2.1, 7E.3 and 7E.4

## Context

Rudra provides authoritative application execution through a long-running host. Independent frontend processes consume application capabilities through authenticated communication.

The initial host implementation associates persistence, exclusive host ownership and native communication endpoints with a common configurable directory.

This association introduces unnecessary coupling between application storage, process ownership and communication.

Future machine-wide filesystem reservations must coordinate operations across workflows belonging to different operating-system users.

## Decision

### Machine-wide persistence

Rudra uses one authoritative machine-wide application data directory and SQLite database.

All Rudra hosts on the same machine access this shared database through independently owned persistence contexts.

Workflow ownership, submission resolution, history restoration and application authorization remain scoped to trusted operating-system identities.

Production host execution uses the platform-defined application data location. Arbitrary persistence directory overrides are prohibited.

Isolated application composition and test fixtures may supply disposable persistence locations.

### Exclusive host ownership

At most one Rudra host may run concurrently per operating-system user on a machine.

Exclusive host ownership is independent of database location, transport selection and communication endpoint configuration.

Competing host instances are rejected before persistence initialization or communication endpoint activation.

Ownership remains retained until application, communication and persistence resource disposal has been confirmed.

Different operating-system users may run independent Rudra hosts concurrently.

### Communication ownership

Communication owns transport resolution, listening endpoint activation,
connection establishment, session coordination and transport resource
disposal. `TransportRegistry` maps implementation keys to inactive factories.
Transport implementations declare their registration metadata and encapsulate
native endpoint configuration and connection mechanics.

The host application owns the enabled listener policy through
`TransportConfiguration`. Registration alone enables no listeners. The default
policy selects the registered native local transport. An explicit enabled list
resolves before endpoint binding, and all listeners bind before session
admission. A partial bind failure rolls back acquired listeners.

The client selects one transport for each connection lifecycle.

Default local connectivity uses the native platform's supported communication mechanism.

The initial implementation uses Unix-domain socket communication on macOS.

### Endpoint configuration

Local communication transports provide deterministic default endpoint configuration.

Host-side transport execution creates and owns its listening endpoint.

Client-side transport execution connects to the corresponding configured endpoint.

Explicit transport configuration may override the default communication endpoint without changing application persistence or exclusive host ownership.

Frontend applications are not required to resolve host persistence locations, native socket paths or trusted operating-system identities to establish default connectivity.

### SDK connectivity

RudraSdk remains the single public frontend application facade.

Application capabilities are composed independently of connection establishment and transport selection.

The SDK supports default connectivity and explicitly configured connectivity through one application execution architecture.

The connected host owns the filesystem target. The filesystem open response
supplies its authoritative identity and the workflow Start handler attaches it
before submitting the durable domain command. Observations, workflow identity
and persisted history retain their existing target semantics.

Disconnected SDK instances reject application operations.

Connection replacement requires confirmed disposal of previously owned communication resources. Previously submitted application operations are never implicitly repeated.

The authenticated host serves composite state reads and subscriptions from
the same owner-scoped publication lifecycle. A fresh SDK read revalidates
workflow evidence before reading the current composite. Publication
revisions identify accepted snapshots within a host generation and do not
identify workflow journal versions. Connection replacement retires the
previous observation. A subsequent subscription synchronizes from the
host's latest available publication.

State Read and State Delivery share a strict map of fields registered by
feature-owned application-state codecs. The standard composition retains
the version 1 message identities and the existing `workflows` payload.
Peers configured with additional required slices must agree on field names
and feature representations. Missing or unknown fields fail decoding. No
capability negotiation is performed.

### Authentication

The initial local implementation retains native peer credential verification and existing host application authorization.

Future authentication mechanisms should remain independently composable with compatible transports.

Additional authentication contracts, remote identity mapping, pairing and network transport implementations are deferred until required.

### Filesystem reservations

Future filesystem reservations operate across all Rudra workflows and operating-system users on the machine.

Conflicting reservations must be rejected through transactional validation and acquisition within the shared authoritative persistence domain.

Reservation acquisition and its associated durable workflow outcome must remain coordinated.

Filesystem identity, overlapping directory reservations, reservation lifetime and execution-time revalidation remain subjects of the relevant cleanup implementation.

Rudra reservations coordinate Rudra operations. They do not guarantee exclusion of unrelated applications or operating-system processes.

### Trust boundary

The initial shared persistence model assumes cooperative Rudra host execution.

Deliberate external modification of the SQLite database is outside the initial threat model.

Application integrity validation, owner-scoped operations, transactional safety and execution-time revalidation remain mandatory.

Database tamper detection and stronger persistence isolation may be introduced separately.

### Native resource layout

The initial macOS layout uses the machine-wide application support directory:

```text
/Library/Application Support/Rudra/
    rudra.sqlite
    runtime/
        <uid>/
            rudra.sock
            rudra.lock
```

Database storage is shared between authorized Rudra users.

Native listening endpoints and exclusive host ownership resources remain user-scoped and protected.

The concrete native provisioning mechanism must establish appropriate directory ownership, permissions and SQLite auxiliary-file accessibility.

The capability-specific host implementation validates ownership and storage,
and the Unix transport validates its socket directory. They share the UID,
runtime location and no-follow metadata primitives under the macOS platform
package. Filesystem inspection also reuses the Darwin metadata binding.
Native peer credentials and endpoint handling remain in Communication.

### Lifecycle and installation

Installation validates and provisions the machine-wide app and storage,
and the intended user's private runtime without starting the host or
configuring automatic login. The host owns explicit startup,
which may ask for provisioning and separately offer login registration.
Required resources and authenticated readiness are verified before the
start command succeeds. SDK connections remain passive. Explorer can
offer to delegate local absence to explicit startup and exits when
delegation completes.

macOS installs a signed GUI-less `Rudra.app`. A bundled LaunchAgent
registered through `SMAppService` may start at registration and at login.
The agent has no automatic restart or demand activation. Service Management
provides registration and authorization observations. Runtime availability
comes from native execution ownership and authenticated application state.
Explicit managed startup uses Launch Services to open the installed bundle
in the intended user's graphical session, independently of native login
authorization. Both paths use the same managed host entrypoint, and macOS
attributes filesystem access to the installed app.
Apple documents immediate LaunchAgent bootstrapping on registration and
termination of a running agent on unregistration.
[Registration](https://developer.apple.com/documentation/servicemanagement/smappservice/register%28%29),
[unregistration](https://developer.apple.com/documentation/servicemanagement/smappservice/unregister%28%29).

`host login enable` checks the existing installation and uses the same
registration path as startup. An existing registration retains its macOS
approval state. `host login disable` checks the resulting Service Management
status and holds the per-user execution lease throughout native unregistration.
If a host owns that lease, the user stops it explicitly before retrying.
Rudra leaves external launchd policy in place. The SDK's
`HostServiceManager` defines the operation without native status types.
Host composition selects the macOS implementation, and the managed
process-control messages are shared lifecycle code.

Managed hosts accept graceful shutdown through their existing authenticated
IPC endpoint. Darwin process-exit observation and the execution lease
confirm termination. Stop preserves automatic login configuration.
Foreground hosts keep control of their own shutdown.
Uninstallation requires administrator authorization and exclusive
installation ownership. The native contributions inspect login, runtime,
executable, storage and authorization resources before mutation and
revalidate them before removal. A busy host is stopped explicitly by
its operator. The installer reports completed, blocked and pending
contributions and leaves completed removals applied on failure.

`host uninstall --user <username>` removes the intended user's native
login registration, private runtime and service coordination. Group
membership still grants access to retained workflow history and can be
reused on reinstallation. `--all` removes the shared app and its bundled
components, all identified runtimes and service locks, and the machine
coordination file. It retains the SQLite database and recovery files,
storage permissions and memberships that protect history. `--all --purge`
requires affirmative confirmation and removes this retained data and its
dedicated authorization group. Read-only removal plans use the same
portable contribution registry and native inspection.

macOS inventory combines Directory Services group membership, runtime
UIDs and known service files in local homes. Service Management confirms
unregistration in each affected account's graphical session using the
signed installed app. When native confirmation remains unavailable,
the app is retained and the command reports the affected account or
invalid bundle. A root-owned confirmation permits retry after app
retirement and a later purge. macOS can retain its own historical
Login Items records. [Apple Service Management installer guidance](https://developer.apple.com/documentation/ServiceManagement/updating-your-app-package-installer-to-use-the-new-service-management-api)

Service commands take shared machine ownership before per-user service
ownership. User lock retirement takes the existing inode under the
exclusive machine lease. The machine lock is unlinked only after all
other resource verification. A fresh installer may then open a new
inode. Acquisition validates the descriptor against the current pathname,
which prevents a retired descriptor from authorizing competing changes.
See the [disposable native acceptance procedure](../DEVELOPMENT.md#disposable-machine-removal-acceptance).

The installer preserves a compatible existing executable bundle and rejects
different or damaged contents. An explicit authorized upgrade operation
is deferred to a separate release-management slice.

Legacy LaunchAgent configurations are preserved when their
loaded ownership cannot be safely established. The retired launchctl
implementation coupled product operations to a native service inventory
and status diagnostics. Demand activation would give SDK connections an
execution side effect and prevent host stop from staying stopped until the
next explicit start or configured login.

## Consequences

- Persistence becomes a shared machine-wide coordination boundary.
- Independent hosts retain native operating-system permissions and user-scoped application execution.
- SQLite transaction contention and concurrent initialization must be handled safely across processes.
- Default client connectivity becomes independent of host persistence configuration.
- Additional transports can be introduced without changing application services or host execution semantics.
- Host endpoint overrides cannot establish additional host instances or independent persistence domains.
- Frontends retain no local application execution or persistence fallback.
- Cross-process and multi-user verification become explicit implementation requirements.

## Superseded decisions

This ADR supersedes directory-scoped host exclusivity and mandatory frontend or host application composition of concrete communication transports.

Earlier architectural decisions concerning SDK-first execution, event sourcing, hierarchical ownership, workflow safety and feature isolation remain applicable.
