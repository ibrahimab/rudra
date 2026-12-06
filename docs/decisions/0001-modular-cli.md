# ADR 0001 — Modular Rudra CLI

Status: Accepted

## Context

Rudra's CLI supports independently developed product features and repository
tools. Both use the same command framework. Installed bundles expose only
commands supported for production use.

## Decision

### 1. One CLI framework

`RudraCli` owns registration, dispatch, usage diagnostics, and the invocation
lifecycle. Dart's `args` package supplies the command parser, aliases, and
generated help.

Application composition supplies independent presentation and diagnostic
destinations. `RudraCli` routes generated root and command help to the
presentation sink and usage exceptions to the diagnostic sink. The defaults
are stdout and stderr respectively. Features receive their output dependencies
at composition.

### 2. Module contract

A feature implements `RudraCliModule` and supplies `CommandContribution`
descriptors. Each descriptor declares a canonical name, aliases, availability,
a lazy factory, and any independently contributed children. Registration is
explicit and deterministic. Modules describe their contributions without doing
I/O or acquiring execution resources.

`CommandAvailability.all` is the default.
`CommandAvailability.development` covers repository-only actions. The
registry filters each node before invoking its factory. An unavailable
parent excludes its entire branch. A product group may have children of
either availability. Command names and aliases must be unique among the
available siblings. Module identifiers must be unique within an invocation.

The registry attaches only available commands to `args`, so dispatch, aliases,
subcommand discovery, and help operate on the same command tree. Registration
ends when execution starts.

### 3. Dependency direction

CLI feature modules adapt SDK capabilities for the command line. The SDK
and target contracts do not depend on the CLI. Product commands that require
authoritative application capabilities use the invocation's connected SDK.
The development-only playground composes authoritative filesystem capabilities
directly for experiments.

### 4. Composition and build profile

`apps/cli/bin/rudra.dart` handles private host entrypoints first and delegates
public calls to `compose_cli()`. The Dart compile-time declaration
`rudra.development` defaults to false. The root `./rudra` launcher enables
it and production bundles use the default. Installed executables have no
runtime profile selector.

Compile-time guards surround development service construction and references
to development execution factories, including checkout-based host bundle
preparation. Keep development implementation references in compile-time
development branches when contributing children to product groups. Dart AOT
can then discard those implementations. Checkout validation applies only to
development public invocations.

`./rudra build` verifies the compiled executable using the composed
contribution metadata, including inherited exclusions and aliases. The
verifier checks help and dispatch rejection. Independent regression tests
also exercise both build profiles and mixed-availability command trees.

### 5. Exit statuses

`RudraExitCode` defines application-owned process statuses. Commands preserve
external process exit codes where appropriate. Unexpected errors propagate.

### 6. Workspace tests

The development test command discovers package suites through
`dart pub workspace list` and forwards test-name and tag selectors to
Dart's test runner. Tests use isolated data and keep their feature ownership.

## Consequences

One framework and composition path support installed use and repository
development. Features can add subcommands without implementing their own
parser. Command declarations are explicit and provide the metadata the
release build uses to check the compiled command surface.
