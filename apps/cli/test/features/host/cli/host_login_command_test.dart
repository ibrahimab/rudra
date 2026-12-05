import 'package:rudra_cli/rudra_cli.dart';
import 'package:rudra_cli/src/features/host/cli/host_cli_module.dart';
import 'package:test/test.dart';

/// Verifies user-directed login dispatch and error reporting through injected
/// host operations.
void main() {
  late List<bool> calls;
  RudraCli create_cli() =>
      RudraCli(error_output: StringBuffer())..register_module(
        HostCliModule(
          run_host: ({required on_ready}) => fail('Unexpected host execution.'),
          set_login_enabled: (enabled) async {
            calls.add(enabled);
            return RudraExitCode.success.value;
          },
          output: StringBuffer(),
          error_output: StringBuffer(),
        ),
      );

  setUp(() {
    calls = [];
  });

  test('login commands delegate the requested configuration', () async {
    expect(
      await create_cli().run(['host', 'login', 'enable']),
      RudraExitCode.success.value,
    );
    expect(
      await create_cli().run(['host', 'login', 'disable']),
      RudraExitCode.success.value,
    );
    expect(calls, [true, false]);
  });

  test('login commands reject extra arguments before delegation', () async {
    expect(
      await create_cli().run(['host', 'login', 'disable', 'extra']),
      RudraExitCode.invalid_usage.value,
    );
    expect(calls, isEmpty);
  });
}
