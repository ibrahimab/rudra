import 'dart:io';

import 'package:rudra_host/src/plugins/service/macos/native/macos_launchctl_failure.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

import 'fixtures/macos_service_manager_fixture.dart';

/// Verifies complete native service lifecycle composition.
///
/// Uses real disposable configuration filesystem resources and
/// synthetic launchctl execution.
///
/// Native process ownership is tested independently.
void main() {
  late MacOsServiceManagerFixture fixture;

  group('MacOsHostServiceManager', () {
    setUp(() async {
      fixture = await MacOsServiceManagerFixture.create();
    });

    tearDown(() async {
      await fixture.dispose();
    });

    group('inspection', () {
      test('construction does not inspect or acquire native resources', () {
        expect(fixture.native.commands, isEmpty);
        expect(fixture.acquisition_count, 0);
        expect(File(fixture.files.configuration_path).existsSync(), isFalse);
      });

      test(
        'inspection performs no mutation or ownership acquisition',
        () async {
          final status = await fixture.manager.inspect();

          expect(status.installation, HostServiceInstallation.absent);
          expect(status.is_registered, isFalse);
          expect(status.is_running, isFalse);

          expect(fixture.native.mutations, isEmpty);
          expect(fixture.acquisition_count, 0);
        },
      );

      test(
        'reports unknown conditions for an unavailable graphical domain',
        () async {
          await fixture.install();

          fixture.native.domain_available = false;

          final status = await fixture.manager.inspect();

          expect(status.installation, HostServiceInstallation.installed);
          expect(status.is_registered, isNull);
          expect(status.is_running, isNull);
          expect(status.is_enabled, isNull);

          expect(fixture.native.mutations, isEmpty);
        },
      );

      test('reports incompatible configuration independently', () async {
        await fixture.install();

        File(fixture.files.configuration_path)
            .writeAsStringSync('Externally modified configuration');

        final status = await fixture.manager.inspect();

        expect(status.installation, HostServiceInstallation.incompatible);
        expect(fixture.native.mutations, isEmpty);
      });

      test(
        'does not recognize an incompatible registration as managed',
        () async {
          await fixture.install();

          fixture.native.load(is_running: true);
          fixture.native.foreign_registration = true;

          final status = await fixture.manager.inspect();

          expect(status.is_installed, isTrue);
          expect(status.is_registered, isNull);
          expect(status.is_running, isNull);
        },
      );
    });

    group('installation', () {
      test(
        'installs configuration without registering or activating',
        () async {
          await fixture.manager.install();

          final status = await fixture.manager.inspect();

          expect(status.is_installed, isTrue);
          expect(status.start_on_login, isFalse);
          expect(status.is_registered, isFalse);
          expect(status.is_running, isFalse);

          expect(fixture.native.mutations, isEmpty);
        },
      );

      test(
        'preserves existing startup and native activation policies',
        () async {
          await fixture.install(start_on_login: true);

          await fixture.manager.disable();

          final path = fixture.files.configuration_path;

          final before = DarwinLStat().inspect(path);

          fixture.native.commands.clear();

          await fixture.manager.install();

          final after = DarwinLStat().inspect(path);
          final status = await fixture.manager.inspect();

          expect(after.inode, before.inode);
          expect(status.start_on_login, isTrue);
          expect(status.is_enabled, isFalse);

          expect(fixture.native.mutations, isEmpty);
        },
      );

      test(
        'rejects a native registration without canonical configuration',
        () async {
          fixture.native.load();

          await expectLater(fixture.manager.install(), throwsStateError);

          expect(File(fixture.files.configuration_path).existsSync(), isFalse);

          expect(fixture.native.mutations, isEmpty);
        },
      );

      test(
        'unknown registration cannot authorize initial installation',
        () async {
          fixture.native.unknown_service = true;

          await expectLater(
            fixture.manager.install(),
            throwsA(isA<MacOsLaunchctlFailure>()),
          );

          expect(File(fixture.files.configuration_path).existsSync(), isFalse);
        },
      );
    });

    group('startup', () {
      test(
        'bootstraps and explicitly activates manual configuration',
        () async {
          await fixture.install();

          await fixture.manager.start();

          expect(fixture.native.mutations, ['bootstrap', 'kickstart']);

          final status = await fixture.manager.inspect();

          expect(status.is_registered, isTrue);
          expect(status.is_running, isTrue);
        },
      );

      test('retains existing recognized native registration', () async {
        await fixture.install();

        fixture.native.load();

        await fixture.manager.start();

        expect(fixture.native.mutations, ['kickstart']);
      });

      test('does not replace an already executing managed service', () async {
        await fixture.install();

        fixture.native.load(is_running: true);

        await fixture.manager.start();

        expect(fixture.native.mutations, isEmpty);
        expect(fixture.probe_count, 0);
      });

      test(
        'bootstrap activation does not issue another activation request',
        () async {
          await fixture.install(start_on_login: true);

          await fixture.manager.start();

          expect(fixture.native.mutations, ['bootstrap']);
          expect(fixture.native.running, isTrue);
        },
      );

      test('waits for delayed automatic bootstrap activation', () async {
        await fixture.install(start_on_login: true);

        fixture.native.automatic_start_delay = 2;

        await fixture.manager.start();

        expect(fixture.native.mutations, ['bootstrap']);
        expect(fixture.native.running, isTrue);
      });

      test('failed automatic bootstrap activation is not retried', () async {
        await fixture.install(start_on_login: true);

        fixture.native.bootstrap_activates = false;

        await expectLater(fixture.manager.start(), throwsStateError);

        expect(fixture.native.mutations, ['bootstrap']);
        expect(fixture.native.registered, isTrue);
        expect(fixture.native.running, isFalse);
      });

      test(
        'explicitly activates an existing inactive automatic definition',
        () async {
          await fixture.install(start_on_login: true);

          fixture.native.load(start_on_login: true);

          await fixture.manager.start();

          expect(fixture.native.mutations, ['kickstart']);
        },
      );

      test('does not implicitly install configuration', () async {
        await expectLater(fixture.manager.start(), throwsStateError);

        expect(fixture.native.mutations, isEmpty);

        expect(File(fixture.files.configuration_path).existsSync(), isFalse);
      });

      test('does not implicitly enable disabled activation policy', () async {
        await fixture.install();

        fixture.native.enabled_override = false;

        await expectLater(fixture.manager.start(), throwsStateError);

        expect(fixture.native.mutations, isEmpty);
      });

      test('unknown activation policy prevents startup', () async {
        await fixture.install();

        fixture.native.unknown_policy = true;

        await expectLater(fixture.manager.start(), throwsStateError);

        expect(fixture.native.mutations, isEmpty);
      });

      test('unknown native registration prevents startup', () async {
        await fixture.install();

        fixture.native.unknown_service = true;

        await expectLater(
          fixture.manager.start(),
          throwsA(isA<MacOsLaunchctlFailure>()),
        );

        expect(fixture.native.mutations, isEmpty);
      });

      test('incompatible registration prevents startup', () async {
        await fixture.install();

        fixture.native.load();
        fixture.native.foreign_registration = true;

        await expectLater(fixture.manager.start(), throwsStateError);

        expect(fixture.native.mutations, isEmpty);
      });

      test('unavailable executable prevents startup', () async {
        await fixture.install();

        fixture.executable_available = false;

        await expectLater(fixture.manager.start(), throwsStateError);

        expect(fixture.native.mutations, isEmpty);
      });

      test(
        'independent foreground ownership prevents native activation',
        () async {
          await fixture.install();

          fixture.foreground_owned = true;

          await expectLater(fixture.manager.start(), throwsStateError);

          expect(fixture.native.mutations, isEmpty);
          expect(fixture.native.registered, isFalse);
        },
      );

      test(
        'preserves registration following failed explicit activation',
        () async {
          await fixture.install();

          fixture.native.failure_command = 'kickstart';

          await expectLater(
            fixture.manager.start(),
            throwsA(
              isA<MacOsLaunchctlFailure>().having(
                (error) => error.result.exitCode,
                'native exit status',
                5,
              ),
            ),
          );

          expect(fixture.native.mutations, ['bootstrap', 'kickstart']);

          expect(fixture.native.registered, isTrue);
          expect(fixture.native.running, isFalse);

          expect(fixture.owns_operation, isFalse);
        },
      );

      test('unconfirmed execution does not repeat kickstart', () async {
        await fixture.install();

        fixture.native.kickstart_activates = false;

        await expectLater(fixture.manager.start(), throwsStateError);

        expect(fixture.native.mutations, ['bootstrap', 'kickstart']);
      });

      test(
        'ownership encompasses observation and final verification',
        () async {
          await fixture.install();

          final before = fixture.acquisition_count;

          await fixture.manager.start();

          expect(fixture.observed_ownership, isNotEmpty);

          expect(fixture.observed_ownership, everyElement(isTrue));

          expect(fixture.acquisition_count, before + 1);
          expect(fixture.release_count, fixture.acquisition_count);
          expect(fixture.owns_operation, isFalse);
        },
      );
    });

    group('shutdown', () {
      test('requests graceful termination and retains registration', () async {
        await fixture.install();

        fixture.native.load(is_running: true);

        await fixture.manager.stop();

        expect(fixture.native.mutations, ['kill']);

        final status = await fixture.manager.inspect();

        expect(status.is_installed, isTrue);
        expect(status.is_registered, isTrue);
        expect(status.is_running, isFalse);
        expect(status.is_enabled, isTrue);
      });

      test(
        'stopped registered service requires no termination command',
        () async {
          await fixture.install();

          fixture.native.load();

          await fixture.manager.stop();

          expect(fixture.native.mutations, isEmpty);
          expect(fixture.native.registered, isTrue);
        },
      );

      test(
        'absent managed registration never terminates foreground host',
        () async {
          await fixture.install();

          fixture.foreground_owned = true;

          await fixture.manager.stop();

          expect(fixture.native.mutations, isEmpty);
          expect(fixture.probe_count, 0);
        },
      );

      test('incompatible registration cannot authorize termination', () async {
        await fixture.install();

        fixture.native.load(is_running: true);
        fixture.native.foreign_registration = true;

        await expectLater(fixture.manager.stop(), throwsStateError);

        expect(fixture.native.mutations, isEmpty);
        expect(fixture.native.running, isTrue);
      });

      test('unknown registration cannot authorize termination', () async {
        await fixture.install();

        fixture.native.unknown_service = true;

        await expectLater(
          fixture.manager.stop(),
          throwsA(isA<MacOsLaunchctlFailure>()),
        );

        expect(fixture.native.mutations, isEmpty);
      });

      test(
        'failed graceful termination does not trigger forced fallback',
        () async {
          await fixture.install();

          fixture.native.load(is_running: true);
          fixture.native.termination_completes = false;

          await expectLater(fixture.manager.stop(), throwsStateError);

          expect(fixture.native.mutations, ['kill']);
          expect(fixture.native.running, isTrue);
          expect(fixture.native.registered, isTrue);
          expect(fixture.owns_operation, isFalse);
        },
      );

      test('native termination failure propagates without fallback', () async {
        await fixture.install();

        fixture.native.load(is_running: true);
        fixture.native.failure_command = 'kill';

        await expectLater(
          fixture.manager.stop(),
          throwsA(isA<MacOsLaunchctlFailure>()),
        );

        expect(fixture.native.mutations, ['kill']);
      });
    });

    group('uninstallation', () {
      test(
        'removes unregistered configuration without native mutation',
        () async {
          await fixture.install();

          await fixture.manager.uninstall();

          expect(fixture.native.mutations, isEmpty);

          expect(File(fixture.files.configuration_path).existsSync(), isFalse);
        },
      );

      test(
        'retires inactive registration before configuration removal',
        () async {
          await fixture.install();

          fixture.native.load();

          await fixture.manager.uninstall();

          expect(fixture.native.mutations, ['bootout']);
          expect(fixture.native.registered, isFalse);

          expect(File(fixture.files.configuration_path).existsSync(), isFalse);
        },
      );

      test('active service prevents uninstallation', () async {
        await fixture.install();

        fixture.native.load(is_running: true);

        await expectLater(fixture.manager.uninstall(), throwsStateError);

        expect(fixture.native.mutations, isEmpty);
        expect(fixture.native.running, isTrue);

        expect(File(fixture.files.configuration_path).existsSync(), isTrue);
      });

      test('failed retirement preserves installed configuration', () async {
        await fixture.install();

        fixture.native.load();
        fixture.native.failure_command = 'bootout';

        await expectLater(
          fixture.manager.uninstall(),
          throwsA(isA<MacOsLaunchctlFailure>()),
        );

        expect(fixture.native.mutations, ['bootout']);

        expect(File(fixture.files.configuration_path).existsSync(), isTrue);
      });

      test('repeated uninstallation performs no native mutation', () async {
        await fixture.install();

        await fixture.manager.uninstall();
        await fixture.manager.uninstall();

        expect(fixture.native.mutations, isEmpty);
      });
    });

    group('activation policy', () {
      test('disablement does not terminate active execution', () async {
        await fixture.install();

        fixture.native.load(is_running: true);

        await fixture.manager.disable();

        expect(fixture.native.mutations, ['disable']);

        final status = await fixture.manager.inspect();

        expect(status.is_enabled, isFalse);
        expect(status.is_running, isTrue);
      });

      test('enablement does not register or start the service', () async {
        await fixture.install();

        fixture.native.enabled_override = false;

        await fixture.manager.enable();

        expect(fixture.native.mutations, ['enable']);

        final status = await fixture.manager.inspect();

        expect(status.is_enabled, isTrue);
        expect(status.is_registered, isFalse);
        expect(status.is_running, isFalse);
      });

      test(
        'already satisfied activation policy performs no mutation',
        () async {
          await fixture.install();

          await fixture.manager.enable();

          expect(fixture.native.mutations, isEmpty);

          await fixture.manager.disable();
          await fixture.manager.disable();

          expect(fixture.native.mutations, ['disable']);
        },
      );

      test('unknown policy prevents native policy mutation', () async {
        await fixture.install();

        fixture.native.unknown_policy = true;

        await expectLater(fixture.manager.disable(), throwsStateError);

        expect(fixture.native.mutations, isEmpty);
      });

      test('policy changes require installed configuration', () async {
        await expectLater(fixture.manager.enable(), throwsStateError);

        await expectLater(fixture.manager.disable(), throwsStateError);

        expect(fixture.native.mutations, isEmpty);
      });
    });

    group('automatic login startup', () {
      test('updates unregistered configuration without activation', () async {
        await fixture.install();

        await fixture.manager.set_start_on_login(true);

        final status = await fixture.manager.inspect();

        expect(status.start_on_login, isTrue);
        expect(status.is_registered, isFalse);
        expect(status.is_running, isFalse);

        expect(fixture.native.mutations, isEmpty);
      });

      test(
        'retires inactive registration before changing configuration',
        () async {
          await fixture.install();

          fixture.native.load();

          await fixture.manager.set_start_on_login(true);

          expect(fixture.native.mutations, ['bootout']);

          final status = await fixture.manager.inspect();

          expect(status.start_on_login, isTrue);
          expect(status.is_registered, isFalse);
        },
      );

      test('actual login policy changes require inactive execution', () async {
        await fixture.install();

        fixture.native.load(is_running: true);

        await expectLater(
          fixture.manager.set_start_on_login(true),
          throwsStateError,
        );

        expect(fixture.native.mutations, isEmpty);

        final status = await fixture.manager.inspect();

        expect(status.start_on_login, isFalse);
        expect(status.is_running, isTrue);
      });

      test(
        'already satisfied login policy does not stop or unregister',
        () async {
          await fixture.install();

          fixture.native.load(is_running: true);

          final path = fixture.files.configuration_path;
          final before = DarwinLStat().inspect(path);

          await fixture.manager.set_start_on_login(false);

          final after = DarwinLStat().inspect(path);

          expect(after.inode, before.inode);
          expect(fixture.native.mutations, isEmpty);
          expect(fixture.native.running, isTrue);
        },
      );

      test('login policy modification preserves native disablement', () async {
        await fixture.install();

        fixture.native.enabled_override = false;

        await fixture.manager.set_start_on_login(true);

        final status = await fixture.manager.inspect();

        expect(status.start_on_login, isTrue);
        expect(status.is_enabled, isFalse);
        expect(fixture.native.mutations, isEmpty);
      });

      test('failed retirement prevents configuration replacement', () async {
        await fixture.install();

        fixture.native.load();
        fixture.native.failure_command = 'bootout';

        await expectLater(
          fixture.manager.set_start_on_login(true),
          throwsA(isA<MacOsLaunchctlFailure>()),
        );

        final status = await fixture.manager.inspect();

        expect(status.start_on_login, isFalse);
        expect(fixture.native.mutations, ['bootout']);
      });
    });
  }, skip: !Platform.isMacOS);
}
