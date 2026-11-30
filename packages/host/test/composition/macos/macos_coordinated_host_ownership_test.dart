import 'dart:async';
import 'dart:io';

import 'package:rudra_communication/rudra_communication.dart';
import 'package:rudra_host/rudra_host.dart';
import 'package:rudra_host/src/ownership/macos/macos_coordinated_host_ownership_provider.dart';
import 'package:rudra_host/src/ownership/macos/macos_installation_ownership.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

import '../../support/host_test_transport_registry.dart';
import '../../support/test_host_transport.dart';
import '../../support/unused_target_inspector.dart';

/// Verifies machine-wide ownership through the actual host lifecycle.
///
/// Uses isolated native ownership resources and controlled
/// communication disposal.
///
/// No test accesses production installation resources.
void main() {
  late Directory directory;
  late MacOsInstallationOwnership installation;
  late MacOsHostOwnershipProvider user_ownership;
  late _RecordingOwnershipProvider ownership;

  group('Coordinated macOS host ownership', () {
    setUp(() async {
      final fixture = await Directory.systemTemp.createTemp(
        'rudra-coordinated-host-',
      );

      directory = Directory(await fixture.resolveSymbolicLinks());

      installation = MacOsInstallationOwnership(
        lock_path: '${directory.path}/installation.lock',
        administrator_uid: macos_effective_uid(),
      );

      final bootstrap = await installation.acquire_installer();
      await bootstrap.release();

      user_ownership = MacOsHostOwnershipProvider(
        runtime_directory: directory.path,
      );

      ownership = _RecordingOwnershipProvider(
        MacOsCoordinatedHostOwnershipProvider(
          installation_ownership: installation,
          user_ownership: user_ownership,
        ),
      );
    });

    tearDown(() async {
      await directory.delete(recursive: true);
    });

    /// Composes an isolated host using the supplied [transport].
    ///
    /// The actual HostComposition owns acquisition and resource disposal.
    HostComposition compose_host(TestHostTransport transport) {
      return HostComposition(
        identity_provider: const MacOsHostIdentity(),
        ownership_provider: ownership,
        resolve_database: () => File('${directory.path}/rudra.sqlite'),
        target_id: 'isolated-macos',
        inspector: const UnusedTargetInspector(),
        communication_factory: ({required codecs, required handlers}) {
          return Communication(
            transport_registry: host_test_transport_registry(transport),
            codecs: codecs,
            handlers: handlers,
          );
        },
      );
    }

    test('host execution retains machine-wide shared ownership', () async {
      final ready = Completer<void>();
      final shutdown = Completer<void>();

      final running = compose_host(TestHostTransport())
          .run(shutdown: shutdown.future, on_ready: (_, _) => ready.complete());

      try {
        await Future.any([ready.future, running]);

        expect(ready.isCompleted, isTrue);

        await expectLater(
          installation.acquire_installer(),
          throwsA(isA<MacOsInstallationBusyException>()),
        );

        await expectLater(
          user_ownership.acquire(),
          throwsA(isA<HostAlreadyOwnedException>()),
        );
      } finally {
        shutdown.complete();
        await running;
      }

      final installer = await installation.acquire_installer();
      await installer.release();

      final user = await user_ownership.acquire();
      await user.release();
    });

    test('per-user acquisition failure releases machine ownership', () async {
      final existing_user = await user_ownership.acquire();

      try {
        await expectLater(
          ownership.acquire(),
          throwsA(isA<HostAlreadyOwnedException>()),
        );

        final installer = await installation.acquire_installer();

        await installer.release();
      } finally {
        await existing_user.release();
      }
    });

    test('storage failure releases both acquired scopes', () async {
      final composition = HostComposition(
        identity_provider: const MacOsHostIdentity(),
        ownership_provider: ownership,
        resolve_database: () {
          throw StateError('Controlled storage resolution failure.');
        },
        target_id: 'isolated-macos',
        inspector: const UnusedTargetInspector(),
      );

      await expectLater(
        composition.run(
          shutdown: Future<void>.value(),
          on_ready: (_, _) => fail('Failed startup must not report readiness.'),
        ),
        throwsStateError,
      );

      final installer = await installation.acquire_installer();
      await installer.release();

      final user = await user_ownership.acquire();
      await user.release();
    });

    test('unconfirmed communication disposal retains both scopes', () async {
      final failure = StateError('Controlled communication disposal failure.');

      final transport = TestHostTransport(on_close: () => throw failure);

      try {
        await expectLater(
          compose_host(transport)
              .run(shutdown: Future<void>.value(), on_ready: (_, _) {}),
          throwsA(same(failure)),
        );

        await expectLater(
          installation.acquire_installer(),
          throwsA(isA<MacOsInstallationBusyException>()),
        );

        await expectLater(
          user_ownership.acquire(),
          throwsA(isA<HostAlreadyOwnedException>()),
        );
      } finally {
        // The controlled fixture deliberately simulates unconfirmed
        // disposal. Explicit test cleanup releases its retained lease
        // after verifying the production fail-closed behavior.
        await ownership.acquired?.release();
      }
    });
  }, skip: !Platform.isMacOS);
}

/// Records the acquired ownership lease for isolated test cleanup.
///
/// Production composition owns its lease without exposing it.
final class _RecordingOwnershipProvider implements HostOwnershipProvider {
  /// Wraps the supplied native [delegate].
  _RecordingOwnershipProvider(this.delegate);

  /// Actual native coordinated ownership provider.
  final HostOwnershipProvider delegate;

  /// Most recently acquired ownership resource.
  HostOwnershipLease? acquired;

  /// Acquires and records the actual delegated ownership lease.
  ///
  /// Native acquisition failures propagate.
  @override
  Future<HostOwnershipLease> acquire() async {
    final lease = await delegate.acquire();

    acquired = lease;

    return lease;
  }
}
