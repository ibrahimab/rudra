import 'dart:io';

import 'package:test/test.dart';

import 'fixtures/macos_service_manager_fixture.dart';

/// Replays diagnostic variations through actual service lifecycle decisions.
void main() {
  group('Managed registration compatibility during lifecycle operations', () {
    late MacOsServiceManagerFixture fixture;

    setUp(() async {
      fixture = await MacOsServiceManagerFixture.create();
      addTearDown(fixture.dispose);
    });

    for (final (policy, automatic, startup_commands) in [
      ('manual', false, ['bootstrap', 'kickstart']),
      ('automatic', true, ['bootstrap']),
    ]) {
      test('$policy startup and shutdown accept platform variation', () async {
        await fixture.install(start_on_login: automatic);
        fixture.native.transform_service_diagnostic = (diagnostic) {
          // Expose the variation only after native activation, and continue
          // to report it during the subsequent graceful shutdown checks.
          if (fixture.native.running ||
              fixture.native.mutations.contains('kill')) {
            return _with_platform_variation(diagnostic);
          }
          return diagnostic;
        };

        await fixture.manager.start();
        expect((await fixture.manager.inspect()).is_running, isTrue);
        expect(fixture.native.mutations, startup_commands);

        await fixture.manager.stop();
        final stopped = await fixture.manager.inspect();
        expect(stopped.is_running, isFalse);
        expect(stopped.is_registered, isTrue);
        expect(stopped.start_on_login, automatic);
        expect(fixture.native.mutations, [...startup_commands, 'kill']);
      });
    }

    test(
      'ambient variation after successful startup permits SIGTERM',
      () async {
        await fixture.install();
        await fixture.manager.start();
        expect((await fixture.manager.inspect()).is_running, isTrue);

        fixture.native.transform_service_diagnostic = _with_platform_variation;

        await fixture.manager.stop();
        final stopped = await fixture.manager.inspect();
        expect(stopped.is_running, isFalse);
        expect(stopped.is_registered, isTrue);
        expect(fixture.native.mutations, ['bootstrap', 'kickstart', 'kill']);
      },
    );

    for (final (name, marker, replacement, reason) in [
      (
        'job-specific PATH',
        '\t\tOSLogRateLimit',
        '\t\tPATH => /usr/bin:/bin\n\t\tOSLogRateLimit',
        'registration is incompatible',
      ),
      (
        'additional launch trigger',
        '\tproperties =',
        '\trun interval = 7200 seconds\n\tproperties =',
        'registration is incompatible',
      ),
      (
        'ambiguous creation mask',
        '\tproperties =',
        '\tumask = 7\n\tproperties =',
        'evidence is insufficient',
      ),
    ]) {
      test('$name after startup prevents SIGTERM', () async {
        await fixture.install();
        await fixture.manager.start();
        expect((await fixture.manager.inspect()).is_running, isTrue);

        fixture.native.transform_service_diagnostic = (diagnostic) =>
            diagnostic.replaceFirst(marker, replacement);

        await expectLater(
          fixture.manager.stop(),
          throwsA(
            isA<StateError>().having(
              (error) => error.message,
              'registration diagnostic',
              contains(reason),
            ),
          ),
        );
        expect(fixture.native.running, isTrue);
        expect(fixture.native.mutations, ['bootstrap', 'kickstart']);
      });
    }
  }, skip: !Platform.isMacOS);
}

/// Models incidental native observations, including new diagnostic fields.
///
/// Native SDK documentation identifies Jetsam as system memory policy.
/// Changing these values in a fixture exercises classification without
/// altering the ambient environment of the real graphical domain.
String _with_platform_variation(String diagnostic) => diagnostic
    .replaceFirst(
      'PATH => /usr/bin:/bin:/usr/sbin:/sbin',
      'PATH => /usr/bin:/bin',
    )
    .replaceFirst('\tdefault environment = {', '''
\tinherited environment = {
\t\tSSH_AUTH_SOCK => /private/tmp/ssh-fixture/agent.5
\t\tSESSION_EXTRA => user-specific
\t}
\tdefault environment = {''')
    .replaceFirst('\tproperties =', '''
\tjetsam priority = 30
\tjetsam memory limit (active) = 256
\tjetsamproperties category = utility
\tminimum runtime = 71
\texit timeout = 17
\tspawn type = future (9)
\tnative statistics = {
\t\tstate = unrelated
\t\tunavailable
\t}
\tproperties =''');
