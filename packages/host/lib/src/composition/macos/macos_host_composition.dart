import 'dart:async';

import 'package:rudra_communication/rudra_communication.dart';
import 'package:rudra_target_inspection/rudra_target_inspection.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';

import '../../identity/macos/macos_identity.dart';
import '../../lifecycle/macos/macos_host_shutdown.dart';
import '../../lifecycle/managed_host_messaging.dart';
import '../../ownership/macos/macos_coordinated_host_ownership_provider.dart';
import '../../storage/macos/macos_host_storage.dart';
import '../host_composition.dart';
import '../../prune/macos/macos_prune_mutation.dart';

/// Stable filesystem target identity retained in macOS observations and history.
const _target_id = 'local-macos';

/// Runs the native composition with trusted macOS capabilities.
///
/// [on_ready] receives verified state before authenticated admission.
/// [transport_configuration] optionally selects the listening endpoints.
/// [managed] permits graceful shutdown through authenticated IPC.
/// Startup and disposal failures propagate to the caller.
///
/// Production execution requires a non-root effective identity and
/// an already provisioned machine-wide coordination resource.
///
/// Machine-wide shared ownership and exclusive per-user ownership
/// remain acquired until application resource disposal is confirmed.
///
/// Run on macOS with provisioned host resources and the intended trusted user.
/// This runs the host in the foreground.
///
/// Example:
/// ```dart
/// // prints: the authenticated OS user ID after host initialization
/// await run_macos_host(on_ready: (owner, workflow) => print(owner));
/// ```
Future<void> run_macos_host({
  required HostReadyCallback on_ready,
  TransportConfiguration? transport_configuration,
  bool managed = false,
}) async {
  // Production host execution must retain the intended user's native
  // filesystem identity rather than the installation administrator's.
  if (macos_effective_uid() == 0) {
    throw UnsupportedError(
      'Rudra Host must run as a non-root operating-system user.',
    );
  }
  final inspector = MacOsTargetInspector();
  final composition = HostComposition(
    identity_provider: const MacOsHostIdentity(),
    ownership_provider: const MacOsCoordinatedHostOwnershipProvider(),
    resolve_database: const MacOsHostStorage().resolve,
    require_existing_wal: true,
    target_id: _target_id,
    inspector: inspector,
    traversal: MacOsTargetTraversal(),
    prune_mutation: MacOsPruneMutation(inspector: inspector),
    transport_configuration: transport_configuration,
  );

  final requested = Completer<void>();

  // Catch termination signals before acquiring host resources.
  await const MacOsHostShutdown().run(
    (shutdown) => composition.run(
      shutdown: Future.any([shutdown, requested.future]),
      on_ready: on_ready,
      additional_messaging: [
        ManagedHostMessaging(
          managed
              ? () {
                  if (!requested.isCompleted) requested.complete();
                }
              : null,
        ),
      ],
    ),
  );
}
