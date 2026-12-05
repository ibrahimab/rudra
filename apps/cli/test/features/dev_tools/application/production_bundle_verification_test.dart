import 'dart:async';
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:rudra_cli/rudra_cli.dart';
import 'package:rudra_cli/src/features/dev_tools/application/dev_tasks.dart';
import 'package:test/test.dart';

/// Tests the compiled command-surface check using simulated process output.
void main() {
  test(
    'checks every unavailable path and alias using declared availability',
    () async {
      final module = _FixtureModule();
      final tasks = DevTasks(
        Directory.current,
        command_contributions: () => module.commands,
      );
      final calls = <String>[];

      final result = await tasks.verify_production_bundle(
        Directory.current,
        run: (_, arguments) {
          calls.add(arguments.join(' '));
          return _invoke_production(module, arguments);
        },
      );

      expect(result, 0);
      expect(
        calls,
        containsAll([
          '--help',
          'workspace --help',
          'ws --help',
          'help -- workspace trace',
          'workspace trace',
          'help -- ws tr',
          'ws tr',
          'help -- sandbox reset',
          'sandbox reset',
        ]),
      );
    },
  );

  test(
    'fails if a development command appears in the parent help table',
    () async {
      final module = _FixtureModule();
      final tasks = DevTasks(
        Directory.current,
        command_contributions: () => module.commands,
      );

      final result = await tasks.verify_production_bundle(
        Directory.current,
        run: (_, arguments) async => arguments.join(' ') == 'workspace --help'
            ? ProcessResult(0, 0, '  trace     Run trace.', '')
            : _invoke_production(module, arguments),
      );

      expect(result, 1);
    },
  );

  test(
    'fails if a hidden alias resolves and stops before dispatching it',
    () async {
      final module = _FixtureModule();
      final tasks = DevTasks(
        Directory.current,
        command_contributions: () => module.commands,
      );
      var dispatched = false;

      final result = await tasks.verify_production_bundle(
        Directory.current,
        run: (_, arguments) async {
          if (arguments.join(' ') == 'help -- workspace tr') {
            return ProcessResult(0, 0, 'Hidden command help', '');
          }
          if (arguments.join(' ') == 'workspace tr') dispatched = true;
          return _invoke_production(module, arguments);
        },
      );

      expect(result, 1);
      expect(dispatched, isFalse);
    },
  );

  test(
    'fails when rejected help lookup disagrees with command dispatch',
    () async {
      final module = _FixtureModule();
      final tasks = DevTasks(
        Directory.current,
        command_contributions: () => module.commands,
      );

      final result = await tasks.verify_production_bundle(
        Directory.current,
        run: (_, arguments) async => arguments.join(' ') == 'sandbox reset'
            ? ProcessResult(0, 0, '', '')
            : _invoke_production(module, arguments),
      );

      expect(result, 1);
    },
  );
}

/// Runs actual args help and dispatch in place of spawning a bundle binary.
Future<ProcessResult> _invoke_production(
  _FixtureModule module,
  List<String> arguments,
) async {
  final output = StringBuffer();
  final errors = StringBuffer();
  final cli = RudraCli(error_output: errors)..register_module(module);
  final status = await runZoned(
    () => cli.run(arguments),
    zoneSpecification: ZoneSpecification(
      print: (_, _, _, text) => output.writeln(text),
    ),
  );
  return ProcessResult(0, status, output.toString(), errors.toString());
}

final class _FixtureModule implements RudraCliModule {
  @override
  String get module_id => 'workspace';

  @override
  Iterable<CommandContribution> get commands => [
    CommandContribution(name: 'about', create: () => _Command('about')),
    CommandContribution.group(
      name: 'workspace',
      aliases: ['ws'],
      description: 'Manage the workspace.',
      subcommands: [
        CommandContribution(
          name: 'trace',
          aliases: ['tr'],
          availability: CommandAvailability.development,
          create: () =>
              fail('The production verifier reached a development factory.'),
        ),
      ],
    ),
    CommandContribution.group(
      name: 'sandbox',
      description: 'Manage the sandbox.',
      availability: CommandAvailability.development,
      subcommands: [
        CommandContribution(name: 'reset', create: () => _Command('reset')),
      ],
    ),
  ];
}

final class _Command extends Command<int> {
  _Command(this.name);

  @override
  final String name;

  @override
  String get description => 'Run $name.';

  @override
  int run() => 0;
}
