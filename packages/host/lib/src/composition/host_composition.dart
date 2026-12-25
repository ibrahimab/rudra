import 'dart:async';
import 'dart:io';

import 'package:rudra_communication/rudra_communication.dart';
import 'package:rudra_persistence_sqlite/rudra_persistence_sqlite.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:uuid/uuid.dart';

import 'host_workflow_identity_provider.dart';

/// Receives verified application state after host initialization.
///
/// The supplied owner identifies the trusted operating-system user.
/// The workflow snapshot represents the restored current workflow,
/// or null when no unfinished workflow exists.
///
/// A host invocation can supply on_ready to display the trusted OS user ID and
/// the restored workflow identity after initialization.
typedef HostReadyCallback = void Function(
  String os_user_id,
  WorkflowSnapshot? workflow,
);

/// Executes a configured local host lifecycle.
///
/// [on_ready] receives the verified owner and current workflow.
///
/// The operation retains ownership and application resources until shutdown.
///
/// A foreground CLI composition passes its shutdown future and readiness
/// callback to run_local_host, then awaits disposal before exiting.
typedef HostRunOperation = Future<void> Function({
  required HostReadyCallback on_ready,
});

/// Indicates that an explicitly requested startup workflow operation
/// did not complete successfully.
///
/// Preserves the application outcome responsible for preventing host
/// readiness. Infrastructure and resource-management failures propagate
/// through their existing boundaries.
///
/// `rejected_outcome` is the typed result of the startup workflow operation.
///
/// Example:
/// ```dart
/// final error = HostStartupWorkflowException(outcome: rejected_outcome);
/// print(error); // prints: the startup rejection diagnostic
/// ```
final class HostStartupWorkflowException implements Exception {
  /// Creates a startup failure associated with [outcome].
  ///
  /// Throws [ArgumentError] if the operation completed successfully.
  HostStartupWorkflowException({required this.outcome}) {
    final result = outcome;

    if (result is WorkflowOperationResolved &&
        result.resolution.state == WorkflowSubmissionState.completed) {
      throw ArgumentError.value(
        outcome,
        'outcome',
        'A completed operation is not a startup failure.',
      );
    }
  }

  /// Durable application outcome preventing host readiness.
  final WorkflowOperationOutcome outcome;

  /// Formats the unsuccessful operation's stable classification.
  @override
  String toString() {
    return switch (outcome) {
      WorkflowOperationIdempotencyConflict() =>
        'Startup workflow idempotency conflict.',
      WorkflowOperationResolved(:final resolution) =>
        'Startup workflow ${resolution.state.name}'
            ' (${resolution.rejection_code?.name ?? resolution.quarantine_code?.name ?? resolution.receipt.event_id}).',
    };
  }
}

/// Composes the application resources owned by a Rudra host.
///
/// Establishes trusted ownership and constructs a shared workflow
/// runtime and a user-scoped persistence context for one host lifecycle.
/// Separate production hosts open independent connections to one database.
///
/// Exclusive ownership remains established until communication,
/// authoritative state publication and persistence resource disposal
/// have been confirmed.
///
/// Native host composition supplies the trusted `identity_provider` and
/// `ownership_provider`, the `resolve_database` callback for the provisioned
/// database, and the target `inspector`. The process lifecycle supplies
/// `shutdown`.
///
/// Example:
/// ```dart
/// final composition = HostComposition(
///   identity_provider: identity_provider,
///   ownership_provider: ownership_provider,
///   resolve_database: resolve_database,
///   target_id: 'local-macos',
///   inspector: inspector,
/// );
///
/// await composition.run(
///   shutdown: shutdown,
///   on_ready: (os_user_id, workflow) {
///     print(os_user_id); // prints: the authenticated OS user ID
///     print(workflow?.identity.workflow_id); // prints: the restored workflow ID or null
///   },
/// );
/// ```
final class HostComposition {
  /// Creates a host composition with its required dependencies.
  ///
  /// [identity_provider] resolves the trusted operating-system owner.
  /// [ownership_provider] establishes exclusive ownership before
  /// application resources are constructed.
  /// [resolve_database] supplies the database file after ownership is acquired.
  /// Native composition validates production provisioning in this callback.
  /// [target_id] identifies the configured filesystem target.
  /// [inspector] supplies read-only inspection for the configured
  /// filesystem target.
  /// [traversal] optionally enables authoritative scanning.
  /// [prune_mutation] optionally supplies separate native pruning capability.
  /// [require_existing_wal] verifies that storage has already been configured
  /// for durable multi-user execution. Isolated fixtures may initialize WAL.
  /// [transport_configuration] optionally selects listening endpoints.
  /// [transport_registry] optionally supplies alternative implementations.
  /// [create_instrumentation] supplies feature mappings and host-side hooks.
  /// [communication_factory] optionally substitutes the host-owned
  /// communication implementation using its assembled messaging
  /// configuration.
  ///
  /// Construction retains configuration without acquiring ownership,
  /// opening persistence or binding communication endpoints.
  HostComposition({
    required this.identity_provider,
    required this.ownership_provider,
    required this.resolve_database,
    required this.target_id,
    required this.inspector,
    this.traversal,
    this.prune_mutation,
    this.create_instrumentation,
    this.scan_capture_codecs = const [],
    this.transport_configuration,
    this.transport_registry,
    this.communication_factory,
    this.require_existing_wal = false,
  });

  /// Additional versioned scan representations shared with compatible clients.
  final Iterable<ScanCaptureRecordCodec<TelemetryRecord>> scan_capture_codecs;

  /// Optional factory transferring an instrumentation lifetime to this host.
  final RudraInstrumentation Function()? create_instrumentation;

  /// Platform implementation responsible for trusted identity resolution.
  final HostIdentityProvider identity_provider;

  /// Platform implementation responsible for exclusive host ownership.
  final HostOwnershipProvider ownership_provider;

  /// Resolves the database backing the host-owned persistence context.
  final FutureOr<File> Function() resolve_database;

  /// Authoritative filesystem target for inspection and workflow establishment.
  final String target_id;

  /// Platform-independent inspection capability for the configured target.
  ///
  /// Its concrete implementation is selected by native host composition.
  final TargetInspector inspector;

  /// Native read-only traversal for the configured target, when available.
  final TargetTraversal? traversal;

  /// Native pruning adapter for the configured target, when available.
  final PruneMutation? prune_mutation;

  /// Host policy for listener activation, defaulting to native local connectivity.
  final TransportConfiguration? transport_configuration;

  /// Optional substitute implementation catalog.
  final TransportRegistry? transport_registry;

  /// Optional replacement for the communication subsystem owned by the host.
  final HostCommunicationFactory? communication_factory;

  /// Whether persistence requires an already provisioned WAL-mode file.
  final bool require_existing_wal;

  /// Records whether this composition has entered its lifecycle.
  bool _has_run = false;

  /// Composes and executes one exclusively owned host lifecycle.
  ///
  /// [shutdown] supplies the externally managed termination signal.
  /// [startup_root] optionally requests explicit workflow establishment
  /// at a validated target-native filesystem location.
  /// [additional_messaging] supplies lifecycle handlers owned by the host.
  /// [on_ready] receives the trusted owner and verified current
  /// workflow after initial authoritative state publication and
  /// before client session admission.
  ///
  /// Acquires ownership before constructing application resources
  /// and retains it until communication, authoritative state
  /// publication and persistence disposal have been confirmed.
  ///
  /// Returns after graceful termination and resource disposal.
  ///
  /// Throws [HostAlreadyOwnedException] when this operating-system user
  /// already has a host, or [StateError] for repeated execution or invalid
  /// trusted identity.
  ///
  /// Application, communication, state publication, ownership and
  /// persistence failures propagate to the caller.
  /// Throws [HostStartupWorkflowException] when an explicitly requested
  /// workflow operation does not complete successfully.
  Future<void> run({
    required Future<void> shutdown,
    required HostReadyCallback on_ready,
    TargetPath? startup_root,
    Iterable<ApplicationRequestHandlerModule> additional_messaging = const [],
  }) async {
    if (_has_run) {
      throw StateError('Host composition has already been run.');
    }

    // Claim composition ownership before asynchronous initialization
    // to prevent overlapping execution of the same instance.
    _has_run = true;

    final os_user_id = await identity_provider.resolve();

    if (os_user_id.trim().isEmpty) {
      throw StateError('Trusted OS-user identity must not be blank.');
    }

    // Competing hosts fail before opening persistence or binding endpoints.
    final ownership = await ownership_provider.acquire();

    var persistence_closed = true;

    RudraHost? host;
    RudraInstrumentation? instrumentation;

    try {
      final database = await resolve_database();
      if (!await database.parent.exists()) {
        throw FileSystemException(
          'The host database directory must already exist.',
          database.parent.path,
        );
      }

      final runtime = WorkflowRuntime.standard();
      instrumentation =
          create_instrumentation?.call() ?? RudraInstrumentation();

      final persistence = RudraSqlitePersistence(
        database_file: database,
        scope_id: os_user_id,
        require_existing_wal: require_existing_wal,
        runtime: runtime,
      );

      persistence_closed = false;

      try {
        final application = WorkflowApplication(
          outcomes: instrumentation.events,
          runtime: runtime,
          persistence: persistence,
          identity_provider: HostWorkflowIdentityProvider(
            os_user_id: os_user_id,
          ),
          os_user_id: os_user_id,
        );

        final filesystem_application = FilesystemApplication(
          events: instrumentation.events,
          target_id: target_id,
          inspector: inspector,
        );

        final scan_target = traversal;
        final mutation = prune_mutation;
        host = RudraHost(
          scan_capture_codecs: scan_capture_codecs,
          application: application,
          filesystem_application: filesystem_application,
          validate_start: _validate_start,
          scans: scan_target == null
              ? null
              : ScanApplication(
                  instrumentation: instrumentation,
                  target_id: target_id,
                  filesystem: FilesystemCapabilities(target: scan_target),
                ),
          pruning: mutation == null
              ? null
              : PruneGatekeeper(
                  events: instrumentation.events,
                  target_id: target_id,
                  path_semantics: const PosixTargetPathSemantics(),
                  mutation: mutation,
                  journal: persistence.prune_journal,
                ),
          transport_configuration: transport_configuration,
          transport_registry: transport_registry,
          communication_factory: communication_factory,
          additional_messaging: additional_messaging,
        );

        await host.run(
          shutdown: shutdown,
          on_startup: (application) async {
            // Explicit startup is a new user intention, identified once before
            // invoking the authoritative application operation.
            if (startup_root != null) {
              _validate_start(startup_root);

              final idempotency_key = Uuid().v4();

              final outcome = await application.start(
                target_id: target_id,
                root: startup_root,
                idempotency_key: idempotency_key,
              );

              if (outcome is! WorkflowOperationResolved ||
                  outcome.resolution.state !=
                      WorkflowSubmissionState.completed) {
                throw HostStartupWorkflowException(outcome: outcome);
              }
            }
          },
          on_ready: (state) {
            on_ready(os_user_id, state.workflows.current_workflow);
          },
        );
      } finally {
        // Host execution drains admitted handlers and authoritative
        // observation before persistence disposal.
        await persistence.close();

        persistence_closed = true;
      }
    } finally {
      await instrumentation?.dispose();
      final host_released = host?.resources_released ?? true;

      // Fail closed when either resource owner cannot confirm disposal.
      // Process termination releases native exclusive ownership rather
      // than admitting another host while resources may remain active.
      if (host_released && persistence_closed) {
        await ownership.release();
      }
    }
  }

  /// Validates workflow establishment against the configured local target.
  ///
  /// [root] must be absolute using the local target's native path syntax.
  ///
  /// Throws [ArgumentError] for a relative root. Validation preserves the path
  /// and performs no filesystem or persistence operations.
  void _validate_start(TargetPath root) {
    // This composition currently represents a local filesystem target.
    // Native path interpretation belongs here rather than in the SDK.
    if (!Directory(root.value).isAbsolute) {
      throw ArgumentError.value(
        root.value,
        'root',
        'A local workflow requires an absolute root.',
      );
    }
  }
}
