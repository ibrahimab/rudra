import 'dart:io';

import 'package:rudra_cli/rudra_cli_composition.dart';
import 'package:rudra_cli/src/core/cli/rudra_exit_code.dart';
import 'package:rudra_cli/src/features/host/access/host_access_setup.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

/// Exercises the shared onboarding decision with a disposable user home.
void main() {
  late Directory home;
  late StringBuffer output;
  late int prompts;
  late int launches;
  late int lookups;
  late bool accept;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('rudra-access-test-');
    addTearDown(() => home.delete(recursive: true));
    await Directory('${home.path}/Library').create();
    output = StringBuffer();
    prompts = 0;
    launches = 0;
    lookups = 0;
    accept = false;
  });

  /// Supplies a test-owned home and a settings launcher that only counts calls.
  HostAccessSetup setup({
    bool interactive = true,
    bool launch_succeeds = true,
  }) => HostAccessSetup(
    resolve_home: () async {
      lookups++;
      return home.path;
    },
    is_interactive: () => interactive,
    confirm: (_) async {
      prompts++;
      return accept;
    },
    open_settings: () async {
      launches++;
      return launch_succeeds;
    },
    installed_app: '/Library/Application Support/Rudra.app',
    output: output,
  );

  test(
    'redirected onboarding skips account lookup, preferences and Settings',
    () async {
      expect(await setup(interactive: false).offer(), isFalse);
      expect(lookups, 0);
      expect(prompts, 0);
      expect(launches, 0);
      expect(output.isEmpty, isTrue);
      expect(await Directory('${home.path}/Library').list().isEmpty, isTrue);
    },
  );

  test(
    'targeted root leaves the one-time offer available for a whole-home scan',
    () async {
      expect(
        await setup().offer(scan_root: TargetPath('${home.path}/project')),
        isFalse,
      );
      expect(prompts, 0);
      expect(await Directory('${home.path}/Library').list().isEmpty, isTrue);

      expect(await setup().offer(scan_root: TargetPath(home.path)), isFalse);
      expect(await setup().offer(), isFalse);
      expect(prompts, 1);
      expect(launches, 0);
    },
  );

  test('one concurrent invocation claims the offer and opening settings is explicit', () async {
    accept = true;
    final results = await Future.wait([setup().offer(), setup().offer()]);
    expect(results, unorderedEquals([true, false]));
    expect(prompts, 1);
    expect(launches, 1);
    expect(
      output.toString(),
      contains('Privacy & Security → Full Disk Access'),
    );
    expect(
      output.toString(),
      contains('/Library/Application Support/Rudra.app'),
    );
  });

  test(
    'interactive host start and scan share one offer across invocations',
    () async {
      final setup_flow = setup();
      final cli = compose_cli(
        output: output,
        access_setup: setup_flow,
        start_host: () async => RudraExitCode.success.value,
      );
      expect(await cli.run(['host', 'start']), RudraExitCode.success.value);
      expect(await setup().offer(scan_root: TargetPath(home.path)), isFalse);
      expect(prompts, 1);
      expect(launches, 0);
    },
  );

  test(
    'explicit product host access remains available after declining',
    () async {
      final setup_flow = setup();
      expect(await setup_flow.offer(), isFalse);
      final cli = compose_cli(output: output, access_setup: setup_flow);

      expect(await cli.run(['host', 'access']), RudraExitCode.success.value);
      expect(prompts, 1);
      expect(launches, 1);
    },
  );

  test(
    'explicit redirected host access prints instructions without a GUI',
    () async {
      final cli = compose_cli(
        output: output,
        access_setup: setup(interactive: false),
      );
      expect(await cli.run(['host', 'access']), RudraExitCode.success.value);
      expect(output.toString(), contains('Full Disk Access'));
      expect(launches, 0);
      expect(await Directory('${home.path}/Library').list().isEmpty, isTrue);
    },
  );

  test(
    'opening settings failure leaves manual instructions and defers the scan',
    () async {
      accept = true;
      expect(await setup(launch_succeeds: false).offer(), isTrue);
      expect(
        output.toString(),
        contains('Could not open Full Disk Access automatically.'),
      );
      expect(
        output.toString(),
        contains('/Library/Application Support/Rudra.app'),
      );
    },
  );
}
