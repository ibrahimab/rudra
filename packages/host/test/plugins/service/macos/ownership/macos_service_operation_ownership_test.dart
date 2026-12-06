import 'dart:convert';
import 'dart:io';

import 'package:rudra_host/src/ownership/macos/macos_coordinated_host_ownership_provider.dart';
import 'package:rudra_host/src/ownership/macos/macos_host_ownership_provider.dart';
import 'package:rudra_host/src/ownership/macos/macos_installation_ownership.dart';
import 'package:rudra_host/src/plugins/service/lifecycle/service_operation_lifetime.dart';
import 'package:rudra_host/src/plugins/service/macos/ownership/macos_host_execution_probe.dart';
import 'package:rudra_host/src/plugins/service/macos/ownership/macos_service_operation_ownership.dart';
import 'package:test/test.dart';

import '../configuration/fixtures/launch_agent_configuration_fixture.dart';

/// Verifies native service ownership and independent host execution.
///
/// Tests retain actual Darwin descriptors and disposable filesystem
/// resources. No operating-system service is registered or activated.
void main() {
  const process_timeout = Duration(seconds: 30);

  late LaunchAgentConfigurationFixture fixture;
  late MacOsServiceOperationOwnership ownership;

  /// Returns the persistent fixture service lock pathname.
  String lock_path() =>
      '${fixture.library_path}/'
      '${MacOsServiceOperationOwnership.lock_name}';

  group('MacOsServiceOperationOwnership', () {
    setUp(() async {
      fixture = await LaunchAgentConfigurationFixture.create();

      ownership = MacOsServiceOperationOwnership(
        validation: fixture.validation,
      );
    });

    tearDown(() async {
      await fixture.dispose();
    });

    test('construction performs no native ownership acquisition', () {
      expect(File(lock_path()).existsSync(), isFalse);
      expect(fixture.resolution_count, 0);
    });

    test('excludes competing service operation ownership', () async {
      final first = await ownership.acquire();

      try {
        await expectLater(
          ownership.acquire(),
          throwsA(isA<MacOsServiceOperationBusyException>()),
        );
      } finally {
        await first.release();
      }

      final second = await ownership.acquire();
      await second.release();

      expect(File(lock_path()).existsSync(), isTrue);
    });

    test('rejects a symbolic service lock', () async {
      final target = File('${fixture.home}/unrelated')
        ..writeAsStringSync('unchanged');

      Link(lock_path()).createSync(target.path);

      await expectLater(
        ownership.acquire(),
        throwsA(isA<FileSystemException>()),
      );

      expect(target.readAsStringSync(), 'unchanged');
    });

    test('rejects exposed service lock permissions', () async {
      File(lock_path()).createSync();

      await fixture.chmod(lock_path(), '0644');

      await expectLater(
        ownership.acquire(),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('rejects an unrelated effective user identity', () async {
      fixture.effective_uid = fixture.user.uid + 1;

      await expectLater(ownership.acquire(), throwsStateError);

      expect(File(lock_path()).existsSync(), isFalse);
    });

    test(
      'service ownership does not acquire host execution ownership',
      () async {
        final service = await ownership.acquire();

        try {
          final provider = MacOsHostOwnershipProvider(
            runtime_directory: fixture.home,
          );

          final host = await provider.acquire();

          try {
            final probe = MacOsHostExecutionProbe(
              uid: fixture.user.uid,
              runtime_directory: fixture.home,
            );

            expect(await probe.is_owned(), isTrue);
          } finally {
            await host.release();
          }
        } finally {
          await service.release();
        }
      },
    );

    test('shared machine ownership permits managed host admission', () async {
      final machine = MacOsInstallationOwnership(
        lock_path: '${fixture.home}/installation.lock',
        administrator_uid: fixture.user.uid,
      );

      final provisioned = await machine.acquire_installer();
      await provisioned.release();

      final lifetime = ServiceOperationLifetime([
        machine.acquire_host,
        ownership.acquire,
      ]);

      final provider = MacOsCoordinatedHostOwnershipProvider(
        installation_ownership: machine,
        user_ownership: MacOsHostOwnershipProvider(
          runtime_directory: fixture.home,
        ),
      );

      await lifetime.run(() async {
        // Service management excludes installation but must permit
        // the managed host's independent shared machine lease.
        await expectLater(
          machine.acquire_installer(),
          throwsA(isA<MacOsInstallationBusyException>()),
        );

        final host = await provider.acquire();

        try {
          final probe = MacOsHostExecutionProbe(
            uid: fixture.user.uid,
            runtime_directory: fixture.home,
          );

          expect(await probe.is_owned(), isTrue);
        } finally {
          await host.release();
        }
      });

      final installer = await machine.acquire_installer();
      await installer.release();
    });

    for (final forced in [false, true]) {
      test(
        forced
            ? 'process termination releases service ownership'
            : 'graceful process disposal releases service ownership',
        () async {
          final script = File(
            'test/plugins/service/macos/ownership/'
            'fixtures/hold_service_operation.dart',
          ).absolute;

          final process = await Process.start(Platform.resolvedExecutable, [
            script.path,
            fixture.home,
          ]);

          final diagnostics = process.stderr.transform(utf8.decoder).join();

          final completion = process.exitCode;

          try {
            final readiness = await process.stdout
                .transform(utf8.decoder)
                .transform(const LineSplitter())
                .first
                .timeout(process_timeout);

            expect(readiness, 'ready');

            await expectLater(
              ownership.acquire(),
              throwsA(isA<MacOsServiceOperationBusyException>()),
            );

            if (forced) {
              expect(process.kill(ProcessSignal.sigkill), isTrue);
            } else {
              await process.stdin.close();
            }

            final exit_status = await completion.timeout(process_timeout);

            if (forced) {
              expect(exit_status, isNot(0));
            } else {
              expect(exit_status, 0);
            }
            expect(await diagnostics, isEmpty);

            // Reacquisition uses the same persistent lock entry.
            // No lock deletion or repair is performed.
            final replacement = await ownership.acquire();

            await replacement.release();

            expect(File(lock_path()).existsSync(), isTrue);
          } finally {
            process.kill(ProcessSignal.sigkill);

            await completion.timeout(process_timeout);
            final errors = await diagnostics;
            if (errors.isNotEmpty) printOnFailure(errors);
          }
        },
      );
    }
  }, skip: !Platform.isMacOS);
}
