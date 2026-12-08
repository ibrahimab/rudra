import 'dart:async';
import 'dart:io';

import 'package:rudra_host/src/plugins/service/lifecycle/service_operation_lifetime.dart';
import 'package:rudra_host/src/plugins/service/macos/login/macos_login_integration.dart';
import 'package:rudra_host/src/plugins/service/macos/macos_host_service_manager.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

/// Exercises installation, login and managed execution ordering with injected
/// native operations.
void main() {
  late _HostFixture fixture;

  setUp(() => fixture = _HostFixture());

  test('existing authenticated host satisfies startup without provisioning or login changes', () async {
    fixture.owned = true;
    fixture.ready = true;

    expect(await fixture.start(), isTrue);
    expect(fixture.calls, ['owner', 'ready']);
  });

  test('ownership without readiness blocks duplicate startup', () async {
    fixture.owned = true;

    await expectLater(fixture.start(), throwsStateError);
    expect(fixture.calls, ['owner', 'ready']);
  });

  test('declining missing provisioning prevents login and launch', () async {
    fixture.installation = HostInstallDisposition.change_required;
    fixture.accept_provision = false;

    expect(await fixture.start(), isFalse);
    expect(fixture.calls, ['owner', 'installation', 'provision prompt']);
  });

  test('accepted provisioning completes before readiness and declined login leaves no registration', () async {
    fixture.installation = HostInstallDisposition.change_required;

    expect(await fixture.start(), isTrue);
    expect(fixture.calls, [
      'owner',
      'installation',
      'provision prompt',
      'provision',
      'installation',
      'owner',
      'legacy',
      'login status',
      'login prompt',
      'owner',
      'launch',
      'ready',
    ]);
  });

  test('an unsafe installation blocks prompts and launch', () async {
    fixture.installation = HostInstallDisposition.blocked;

    await expectLater(fixture.start(), throwsA(isA<FileSystemException>()));
    expect(fixture.calls, ['owner', 'installation']);
  });

  test(
    'registration that starts the agent avoids a second managed launch',
    () async {
      fixture.accept_login = true;
      fixture.start_on_register = true;

      expect(await fixture.start(), isTrue);
      expect(fixture.calls.where((entry) => entry == 'register'), hasLength(1));
      expect(fixture.calls, isNot(contains('launch')));
    },
  );

  test(
    'enabled or approval-required login status allows explicit startup',
    () async {
      for (final status in [
        MacOsLoginStatus.enabled,
        MacOsLoginStatus.requires_approval,
      ]) {
        final current = _HostFixture()..login = status;

        expect(await current.start(), isTrue);
        expect(current.calls, contains('launch'));
        expect(current.calls, isNot(contains('login prompt')));
        expect(current.calls, isNot(contains('register')));
      }
    },
  );

  test(
    'legacy registration and failed status inspection allow manual startup',
    () async {
      for (final current in [
        _HostFixture()..legacy = '/fixture/LaunchAgents/legacy.plist',
        _HostFixture()..status_fails = true,
      ]) {
        expect(await current.start(), isTrue);
        expect(current.calls, contains('launch'));
        expect(current.calls, isNot(contains('login prompt')));
        expect(current.reports, hasLength(2));
      }
    },
  );

  test(
    'failed registration is reported and explicit startup still proceeds',
    () async {
      fixture.accept_login = true;
      fixture.registration_fails = true;

      expect(await fixture.start(), isTrue);
      expect(
        fixture.calls,
        containsAllInOrder(['register', 'launch', 'ready']),
      );
      expect(fixture.reports.first, contains('could not be configured'));
    },
  );

  test('an accepted launch still requires authenticated readiness', () async {
    fixture.ready_on_launch = false;

    await expectLater(
      fixture.start(),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('did not reach authenticated readiness'),
        ),
      ),
    );
    expect(
      fixture.calls,
      containsAllInOrder(['login prompt', 'launch', 'ready']),
    );
    expect(fixture.reports, isEmpty);
  });

  test(
    'concurrent requests are excluded and repeated startup reuses the host',
    () async {
      final prompt = Completer<bool>();
      fixture.login_answer = prompt.future;
      final start = fixture.start();
      await fixture.login_prompt.future;

      await expectLater(fixture.start(), throwsStateError);
      expect(fixture.calls, isNot(contains('launch')));
      prompt.complete(false);
      expect(await start, isTrue);
      expect(await fixture.start(), isTrue);
      expect(fixture.calls.where((call) => call == 'launch'), hasLength(1));
    },
  );

  test(
    'stop preserves installation and login settings and is repeatable',
    () async {
      fixture.owned = true;
      fixture.ready = true;

      await fixture.host.stop();
      await fixture.host.stop();
      expect(fixture.calls, ['owner', 'shutdown', 'owner', 'owner', 'owner']);
    },
  );

  test('stop reports failure when shutdown leaves an owner', () async {
    fixture.owned = true;
    fixture.ownership_retained = true;

    await expectLater(fixture.host.stop(), throwsStateError);
    expect(fixture.calls, ['owner', 'shutdown', 'owner']);
  });

  test(
    'explicit enable requires installed resources without provisioning',
    () async {
      for (final disposition in [
        HostInstallDisposition.change_required,
        HostInstallDisposition.blocked,
      ]) {
        final current = _HostFixture()..installation = disposition;
        await expectLater(
          current.configure_login(true),
          throwsA(isA<FileSystemException>()),
        );
        expect(current.calls, ['installation']);
      }
    },
  );

  test('enable is repeatable and leaves a running host in place', () async {
    fixture.owned = true;
    await fixture.configure_login(true);
    await fixture.configure_login(true);

    expect(fixture.owned, isTrue);
    expect(fixture.calls, [
      'installation',
      'legacy',
      'login status',
      'register',
      'installation',
      'legacy',
      'login status',
    ]);
    expect(
      fixture.reports,
      everyElement(contains('eligible to start at login')),
    );
  });

  test(
    'enable reports approval and leaves macOS restrictions in place',
    () async {
      fixture.registration_status = MacOsLoginStatus.requires_approval;
      await fixture.configure_login(true);
      await fixture.configure_login(true);

      expect(fixture.calls.where((entry) => entry == 'register'), hasLength(1));
      expect(
        fixture.reports,
        everyElement(contains('approval in System Settings')),
      );
    },
  );

  test('explicit enable leaves a legacy definition in place', () async {
    fixture.legacy = '/fixture/LaunchAgents/legacy.plist';
    await expectLater(fixture.configure_login(true), throwsStateError);
    expect(fixture.calls, ['installation', 'legacy']);
  });

  test(
    'disable reserves execution, confirms absence and is repeatable',
    () async {
      fixture.login = MacOsLoginStatus.enabled;
      await fixture.configure_login(false);
      fixture.owned = true;
      await fixture.configure_login(false);

      expect(fixture.calls, [
        'validate bundle',
        'login status',
        'reserve execution',
        'unregister',
        'release execution',
        'validate bundle',
        'login status',
      ]);
      expect(fixture.owned, isTrue);
      expect(fixture.reports, everyElement(contains('unregistered')));
    },
  );

  test('disable refuses a running host without requesting shutdown', () async {
    fixture.login = MacOsLoginStatus.enabled;
    fixture.owned = true;

    await expectLater(
      fixture.configure_login(false),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('Stop it before disabling'),
        ),
      ),
    );
    expect(fixture.login, MacOsLoginStatus.enabled);
    expect(fixture.calls, [
      'validate bundle',
      'login status',
      'reserve execution',
    ]);
    expect(fixture.reports, isEmpty);
  });

  test(
    'disable fails if Service Management still reports registration',
    () async {
      fixture.login = MacOsLoginStatus.requires_approval;
      fixture.unregistration_status = fixture.login;

      await expectLater(fixture.configure_login(false), throwsStateError);
      expect(fixture.calls.last, 'release execution');
      expect(fixture.reports, isEmpty);
    },
  );
}

final class _HostFixture {
  final calls = <String>[];
  final reports = <String>[];
  final login_prompt = Completer<void>();
  bool owned = false;
  bool ready = false;
  bool operation_busy = false;
  bool accept_provision = true;
  bool accept_login = false;
  bool start_on_register = false;
  bool ready_on_launch = true;
  bool registration_fails = false;
  bool status_fails = false;
  bool ownership_retained = false;
  Future<bool>? login_answer;
  String? legacy;
  var installation = HostInstallDisposition.satisfied;
  var login = MacOsLoginStatus.not_found;
  var registration_status = MacOsLoginStatus.enabled;
  var unregistration_status = MacOsLoginStatus.not_registered;
  bool execution_reserved = false;

  late final host = MacOsHostServiceManager(
    operations: ServiceOperationLifetime([
      () async {
        if (operation_busy) throw StateError('Competing operation.');
        operation_busy = true;
        return _Lease(() => operation_busy = false);
      },
    ]),
    machine: ServiceOperationLifetime([]),
    inactive_host: ServiceOperationLifetime([
      () async {
        calls.add('reserve execution');
        if (owned) throw const HostAlreadyOwnedException(os_user_id: 'fixture');
        execution_reserved = true;
        return _Lease(() {
          execution_reserved = false;
          calls.add('release execution');
        });
      },
    ]),
    inspect_installation: () async {
      calls.add('installation');
      return HostInstallPlan(
        operation: HostInstallOperation.install,
        entries: [
          HostInstallPlanEntry(
            step_id: 'fixture',
            inspection: HostInstallInspection(
              disposition: installation,
              description: 'fixture installation',
            ),
          ),
        ],
      );
    },
    provision: () async {
      calls.add('provision');
      installation = HostInstallDisposition.satisfied;
    },
    require_login_bundle: () async => calls.add('validate bundle'),
    is_owned: () async {
      calls.add('owner');
      return owned;
    },
    wait_until_ready: (_) async {
      calls.add('ready');
      return ready;
    },
    inspect_login: () async {
      calls.add('login status');
      if (status_fails) throw StateError('Service Management unavailable.');
      return login;
    },
    register_login: () async {
      calls.add('register');
      if (registration_fails) throw StateError('Registration failed.');
      if (start_on_register) {
        owned = true;
        ready = true;
      }
      return login = registration_status;
    },
    unregister_login: () async {
      calls.add('unregister');
      expect(execution_reserved, isTrue);
      return login = unregistration_status;
    },
    legacy_agent: () async {
      calls.add('legacy');
      return legacy;
    },
    launch: () async {
      calls.add('launch');
      owned = true;
      ready = ready_on_launch;
    },
    shutdown: () async {
      calls.add('shutdown');
      if (!ownership_retained) owned = false;
    },
    is_coordinated: () async => true,
  );

  Future<void> configure_login(bool enabled) =>
      host.set_login_enabled(enabled: enabled, report: reports.add);

  Future<bool> start() => host.start(
    report: reports.add,
    confirm: (prompt) async {
      if (prompt.startsWith('Provision')) {
        calls.add('provision prompt');
        return accept_provision;
      }
      calls.add('login prompt');
      login_prompt.complete();
      return login_answer ?? accept_login;
    },
  );
}

final class _Lease implements HostOwnershipLease {
  _Lease(this.on_release);

  final void Function() on_release;

  @override
  Future<void> release() async => on_release();
}
