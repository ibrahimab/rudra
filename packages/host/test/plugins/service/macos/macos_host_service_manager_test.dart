import 'dart:async';
import 'dart:io';

import 'package:rudra_host/src/plugins/service/lifecycle/service_operation_lifetime.dart';
import 'package:rudra_host/src/plugins/service/macos/login/macos_login_integration.dart';
import 'package:rudra_host/src/plugins/service/macos/macos_host_service_manager.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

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
    'registration that starts the agent avoids detached execution',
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
  bool registration_fails = false;
  bool status_fails = false;
  bool ownership_retained = false;
  Future<bool>? login_answer;
  String? legacy;
  var installation = HostInstallDisposition.satisfied;
  var login = MacOsLoginStatus.not_found;

  late final host = MacOsHostServiceManager(
    operations: ServiceOperationLifetime([
      () async {
        if (operation_busy) throw StateError('Competing operation.');
        operation_busy = true;
        return _Lease(() => operation_busy = false);
      },
    ]),
    machine: ServiceOperationLifetime([]),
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
      return MacOsLoginStatus.enabled;
    },
    legacy_agent: () async {
      calls.add('legacy');
      return legacy;
    },
    launch: () async {
      calls.add('launch');
      owned = true;
      ready = true;
    },
    shutdown: () async {
      calls.add('shutdown');
      if (!ownership_retained) owned = false;
    },
    is_coordinated: () async => true,
  );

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
