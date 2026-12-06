import 'dart:async';
import 'dart:io';

import 'package:rudra_cli/src/composition/product_sdk_composition.dart';
import 'package:rudra_communication/rudra_communication.dart';
import 'package:rudra_persistence_sqlite/rudra_persistence_sqlite.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid.dart';

import '../../../../packages/host/test/support/loopback_host_transport.dart';
import '../../../../packages/host/test/support/host_test_transport_registry.dart';

/// Runs the real authoritative host with synthetic authenticated IPC.
///
/// Each consumer receives a fresh SDK and the host starts on first connection.
/// The inspector and SQLite connection reside on the host side of messaging.
///
/// `inspector` is the test's in-memory TargetInspector. The fixture owns the
/// client lifecycle.
///
/// Example:
/// ```dart
/// final host = CliHostFixture(inspector: inspector);
/// final workflow_id = await host.using_client((sdk) async {
///   final state = await sdk.read_state(); // returns: RudraState
///   return state.workflows.current_workflow?.identity.workflow_id;
/// });
/// ```
final class CliHostFixture implements Transport {
  /// Composes a test-owned host. [inspector] supplies synthetic observations,
  /// [target_id] identifies their target, and [database_file] optionally
  /// supplies isolated persistence.
  CliHostFixture({
    required this.inspector,
    this.target_id = 'fixture-target',
    this.database_file,
    this.traversal,
    this.prune_mutation,
  }) {
    addTearDown(_dispose);
  }

  /// Trusted synthetic OS user identity shared by this test fixture.
  static const owner = 'test-os-user';

  /// Target inspector borrowed from the test case.
  final TargetInspector inspector;

  /// Target identity that the fixture host reports to connected clients.
  final String target_id;

  /// Optional host-owned traversal behind the same authenticated transport.
  final TargetTraversal? traversal;

  /// Optional host-owned mutation adapter for explicitly disposable data.
  final PruneMutation? prune_mutation;

  /// Optional isolated database file supplied by the test.
  final File? database_file;

  final _transport = LoopbackHostTransport(os_user_id: owner);
  final _shutdown = Completer<void>();
  Future<void>? _ready;
  Future<void>? _running;
  RudraSqlitePersistence? _persistence;
  Directory? _temporary_directory;

  /// Number of connection attempts observed since construction.
  int connect_count = 0;

  /// Creates a new disconnected frontend for one invocation.
  ProductSdkComposition composition({TargetPath? directory}) =>
      ProductSdkComposition(
        sdk: RudraSdk(),
        working_directory: directory ?? TargetPath('/fixture'),
        connection_params: ConnectionParams(transport: this),
      );

  /// Runs a verification operation through an independent authenticated SDK.
  Future<T> using_client<T>(Future<T> Function(RudraSdk) operation) async {
    final client = composition();
    try {
      return await operation(await client.connect());
    } finally {
      await client.sdk.close();
    }
  }

  /// Reads the current unfinished workflow for the fixture owner, or null when
  /// absent.
  Future<WorkflowSnapshot?> current() => using_client(
    (sdk) async => (await sdk.read_state()).workflows.current_workflow,
  );

  /// Holds the next client's first response after the host has computed it.
  LoopbackResponseBarrier hold_next_response() {
    return _transport.next_response_barrier = LoopbackResponseBarrier();
  }

  /// Creates the client side of the fixture transport connection and records
  /// the attempt.
  @override
  Future<TransportConnection> connect() async {
    connect_count++;
    await (_ready ??= _start());
    return _transport.connect();
  }

  /// Returns the fixture listener used by the in-process host.
  @override
  Future<TransportListener> listen() => _transport.listen();

  Future<void> _start() async {
    final file = database_file ?? await _temporary_database();
    final runtime = WorkflowRuntime.standard();
    final persistence = _persistence = RudraSqlitePersistence(
      database_file: file,
      scope_id: owner,
      runtime: runtime,
    );
    final application = WorkflowApplication(
      runtime: runtime,
      persistence: persistence,
      identity_provider: const _FixtureIdentityProvider(),
      os_user_id: owner,
    );
    final scan_target = traversal;
    final mutation = prune_mutation;
    final host = RudraHost(
      application: application,
      filesystem_application: FilesystemApplication(
        target_id: target_id,
        inspector: inspector,
      ),
      scans: scan_target == null
          ? null
          : ScanApplication(
              target_id: target_id,
              filesystem: FilesystemCapabilities(target: scan_target),
            ),
      pruning: mutation == null
          ? null
          : PruneGatekeeper(
              target_id: target_id,
              path_semantics: const PosixTargetPathSemantics(),
              mutation: mutation,
              journal: persistence.prune_journal,
            ),
      validate_start: (root) {
        if (!root.value.startsWith('/')) {
          throw ArgumentError('Invalid fixture workflow root.');
        }
      },
      transport_registry: host_test_transport_registry(this),
    );
    final ready = Completer<void>();
    final running = _running = host.run(
      shutdown: _shutdown.future,
      on_ready: (_) => ready.complete(),
    );
    running.ignore();
    await Future.any([ready.future, running]);
  }

  Future<File> _temporary_database() async {
    final directory = _temporary_directory = await Directory.systemTemp
        .createTemp('rudra-cli-host-');
    return File('${directory.path}/rudra.sqlite');
  }

  Future<void> _dispose() async {
    _shutdown.complete();
    try {
      await _running;
    } finally {
      try {
        await _persistence?.close();
      } finally {
        await _temporary_directory?.delete(recursive: true);
      }
    }
  }
}

final class _FixtureIdentityProvider implements WorkflowIdentityProvider {
  const _FixtureIdentityProvider();

  @override
  Future<WorkflowIdentity> propose_identity(
    PendingWorkflowCommand submission,
  ) async {
    final command = submission.command as WorkflowStartEvent;
    return WorkflowIdentity(
      workflow_id: Uuid().v4(),
      os_user_id: CliHostFixture.owner,
      target_id: command.target_id,
      root: command.root,
    );
  }
}
