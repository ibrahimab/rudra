import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:test/test.dart';

/// Verifies native launchctl command construction and authorization.
///
/// Every subprocess is substituted with an isolated fixture.
/// No test registers, activates or modifies an operating-system service.
void main() {
  const uid = 501;
  const label = 'nl.ingeniousdev.rudra.host';
  const domain = 'gui/501';
  const target = '$domain/$label';

  const configuration_path = '/Users/alice/Library/LaunchAgents/$label.plist';

  late _LaunchctlFixture fixture;
  late DarwinLaunchctl launchctl;

  setUp(() {
    fixture = _LaunchctlFixture();

    launchctl = DarwinLaunchctl(
      uid: uid,
      label: label,
      run: fixture.run,
      effective_uid: fixture.resolve_identity,
    );
  });

  group('DarwinLaunchctl configuration', () {
    test('construction performs no native operations', () {
      expect(fixture.commands, isEmpty);
      expect(fixture.identity_resolution_count, 0);
    });

    test('constructs the graphical login domain', () {
      expect(launchctl.domain_target, domain);
    });

    test('constructs the fully qualified service target', () {
      expect(launchctl.service_target, target);
    });

    test('rejects invalid native user identifiers', () {
      for (final invalid_uid in [-1, 0, 0xffffffff, 0x100000000]) {
        expect(
          () =>
              DarwinLaunchctl(uid: invalid_uid, label: label, run: fixture.run),
          throwsArgumentError,
        );
      }

      expect(fixture.commands, isEmpty);
    });

    test('rejects ambiguous native service labels', () {
      for (final invalid_label in [
        '',
        ' ',
        '-service',
        'gui/501/service',
        '../service',
        'service label',
        'service\n',
        'service\r',
        'service\u0000',
      ]) {
        expect(
          () =>
              DarwinLaunchctl(uid: uid, label: invalid_label, run: fixture.run),
          throwsArgumentError,
        );
      }

      expect(fixture.commands, isEmpty);
    });

    test('rejects invalid configuration paths before execution', () async {
      for (final invalid_path in [
        '',
        'relative/service.plist',
        '../service.plist',
        '/absolute/configuration',
        '/absolute/service\u0000.plist',
        '/absolute/service\n.plist',
        '/absolute/service\r.plist',
      ]) {
        await expectLater(
          launchctl.bootstrap(invalid_path),
          throwsArgumentError,
        );
      }

      expect(fixture.commands, isEmpty);
    });
  });

  group('DarwinLaunchctl native commands', () {
    test('inspects the graphical login domain', () async {
      await launchctl.inspect_domain();

      expect(fixture.commands.single.arguments, ['print', domain]);
    });

    test('inspects only the configured service', () async {
      await launchctl.inspect_service();

      expect(fixture.commands.single.arguments, ['print', target]);
    });

    test('inspects activation policy for the managed domain', () async {
      await launchctl.inspect_disabled();

      expect(fixture.commands.single.arguments, ['print-disabled', domain]);
    });

    test('registers the supplied configuration in the domain', () async {
      await launchctl.bootstrap(configuration_path);

      expect(fixture.commands.single.arguments, [
        'bootstrap',
        domain,
        configuration_path,
      ]);
    });

    test('preserves configuration paths containing spaces', () async {
      const path = '/Users/alice/Application Data/service.plist';

      await launchctl.bootstrap(path);

      expect(fixture.commands.single.arguments, ['bootstrap', domain, path]);
    });

    test('unregisters only the fully qualified service', () async {
      await launchctl.bootout();

      expect(fixture.commands.single.arguments, ['bootout', target]);
    });

    test('requests activation without forced replacement', () async {
      await launchctl.kickstart();

      expect(fixture.commands.single.arguments, ['kickstart', '-p', target]);
    });

    test('requests graceful termination through launchd', () async {
      await launchctl.terminate();

      expect(fixture.commands.single.arguments, ['kill', 'SIGTERM', target]);
    });

    test('enables only the configured service', () async {
      await launchctl.enable();

      expect(fixture.commands.single.arguments, ['enable', target]);
    });

    test('disables only the configured service', () async {
      await launchctl.disable();

      expect(fixture.commands.single.arguments, ['disable', target]);
    });

    test('uses the absolute native executable pathname', () async {
      await launchctl.inspect_service();

      expect(fixture.commands.single.executable, '/bin/launchctl');
    });
  });

  group('DarwinLaunchctl authorization', () {
    test('permits administrator inspection', () async {
      fixture.effective_uid = 0;

      await launchctl.inspect_domain();
      await launchctl.inspect_service();
      await launchctl.inspect_disabled();

      expect(fixture.commands, hasLength(3));
    });

    test('rejects every administrator mutation', () async {
      fixture.effective_uid = 0;

      final mutations = <Future<ProcessResult> Function()>[
        () => launchctl.bootstrap(configuration_path),
        launchctl.bootout,
        launchctl.kickstart,
        launchctl.terminate,
        launchctl.enable,
        launchctl.disable,
      ];

      for (final mutation in mutations) {
        await expectLater(mutation(), throwsStateError);
      }

      expect(fixture.commands, isEmpty);
    });

    test('rejects inspection under an unrelated user', () async {
      fixture.effective_uid = 502;

      await expectLater(launchctl.inspect_domain(), throwsStateError);

      await expectLater(launchctl.inspect_service(), throwsStateError);

      await expectLater(launchctl.inspect_disabled(), throwsStateError);

      expect(fixture.commands, isEmpty);
    });

    test('rejects mutation under an unrelated user', () async {
      fixture.effective_uid = 502;

      final mutations = <Future<ProcessResult> Function()>[
        () => launchctl.bootstrap(configuration_path),
        launchctl.bootout,
        launchctl.kickstart,
        launchctl.terminate,
        launchctl.enable,
        launchctl.disable,
      ];

      for (final mutation in mutations) {
        await expectLater(mutation(), throwsStateError);
      }

      expect(fixture.commands, isEmpty);
    });

    test('revalidates effective identity before every operation', () async {
      await launchctl.inspect_service();

      fixture.effective_uid = 502;

      await expectLater(launchctl.kickstart(), throwsStateError);

      expect(fixture.commands, hasLength(1));
    });
  });

  group('DarwinLaunchctl native results', () {
    test('preserves successful process results', () async {
      final result = ProcessResult(123, 0, 'Native service observation', '');

      fixture.result = result;

      expect(await launchctl.inspect_service(), same(result));
    });

    test('preserves unsuccessful inspection results', () async {
      final result = ProcessResult(123, 1, '', 'Operation not permitted');

      fixture.result = result;

      expect(await launchctl.inspect_service(), same(result));
    });

    test('preserves unsuccessful mutation results', () async {
      final result = ProcessResult(123, 5, '', 'Native registration failed');

      fixture.result = result;

      expect(await launchctl.bootstrap(configuration_path), same(result));
    });

    test('propagates native process execution failures', () async {
      final failure = ProcessException('/bin/launchctl', [
        'print',
        target,
      ], 'Unable to execute native command');

      fixture.failure = failure;

      await expectLater(launchctl.inspect_service(), throwsA(same(failure)));
    });
  });
}

/// Records native launchctl invocations without executing them.
///
/// Supplies controlled process results and effective identity
/// observations to the native capability.
final class _LaunchctlFixture {
  /// Creates an inactive native command fixture.
  _LaunchctlFixture();

  /// Effective native identity returned to the capability.
  int effective_uid = 501;

  /// Number of requested effective identity observations.
  int identity_resolution_count = 0;

  /// Native subprocess invocations in execution order.
  final commands = <({String executable, List<String> arguments})>[];

  /// Controlled native subprocess result.
  ProcessResult result = ProcessResult(123, 0, '', '');

  /// Optional native execution failure.
  Object? failure;

  /// Records a native subprocess invocation.
  ///
  /// [executable] identifies the requested native executable.
  /// [arguments] retains its individual argument values.
  ///
  /// Returns the controlled [result] or propagates [failure].
  Future<ProcessResult> run(String executable, List<String> arguments) async {
    commands.add((
      executable: executable,
      arguments: List<String>.unmodifiable(arguments),
    ));

    final error = failure;

    if (error != null) {
      throw error;
    }

    return result;
  }

  /// Records and returns the controlled effective native identity.
  int resolve_identity() {
    identity_resolution_count++;

    return effective_uid;
  }
}
