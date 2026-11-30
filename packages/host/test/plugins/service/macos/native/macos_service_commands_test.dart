import 'dart:io';

import 'package:rudra_host/src/plugins/service/macos/native/macos_launchctl_failure.dart';
import 'package:rudra_host/src/plugins/service/macos/native/macos_service_commands.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:test/test.dart';

/// Verifies explicit native mutation failure propagation.
void main() {
  const uid = 501;
  const label = 'nl.ingeniousdev.rudra.host';

  late MacOsServiceCommands commands;
  late ProcessResult result;
  late List<List<String>> executions;

  setUp(() {
    executions = [];

    result = ProcessResult(123, 0, '', '');

    commands = MacOsServiceCommands(
      launchctl: DarwinLaunchctl(
        uid: uid,
        label: label,
        effective_uid: () => uid,
        run: (executable, arguments) async {
          expect(executable, '/bin/launchctl');

          executions.add(List<String>.of(arguments));

          return result;
        },
      ),
    );
  });

  test('preserves successful native command evidence', () async {
    result = ProcessResult(123, 0, '4567\n', '');

    expect(await commands.kickstart(), same(result));

    expect(executions, [
      ['kickstart', '-p', 'gui/$uid/$label'],
    ]);
  });

  test('preserves unsuccessful original native results', () async {
    result = ProcessResult(123, 5, '', 'Input/output error');

    await expectLater(
      commands.kickstart(),
      throwsA(
        isA<MacOsLaunchctlFailure>()
            .having((error) => error.operation, 'operation', 'kickstart')
            .having((error) => error.result, 'result', same(result)),
      ),
    );

    expect(executions, hasLength(1));
  });

  test('does not retry or translate a failed termination', () async {
    result = ProcessResult(123, 113, '', 'Service unavailable');

    await expectLater(
      commands.terminate(),
      throwsA(isA<MacOsLaunchctlFailure>()),
    );

    expect(executions, [
      ['kill', 'SIGTERM', 'gui/$uid/$label'],
    ]);
  });

  test('activation policy commands do not start or stop execution', () async {
    await commands.set_enabled(false);
    await commands.set_enabled(true);

    expect(executions, [
      ['disable', 'gui/$uid/$label'],
      ['enable', 'gui/$uid/$label'],
    ]);
  });
}
