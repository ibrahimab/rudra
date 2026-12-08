import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:rudra_cli/rudra_cli.dart';
import 'package:rudra_cli/src/features/dev_tools/application/dev_tasks.dart';
import 'package:test/test.dart';

/// Tests the compiled command-surface check using simulated process output.
void main() {
  late StringBuffer output;
  late StringBuffer errors;

  setUp(() {
    output = StringBuffer();
    errors = StringBuffer();
  });

  /// Assembles a verifier with independently captured reports and diagnostics.
  DevTasks verifier_for(_FixtureModule module) => DevTasks(
    Directory.current,
    command_contributions: () => module.commands,
    output: output,
    error_output: errors,
  );

  test('macOS packages the login agent attribution and uses the selected signing identity', () async {
    final temporary = await Directory.systemTemp.createTemp(
      'rudra-signing-test-',
    );
    addTearDown(() => temporary.delete(recursive: true));
    final directory = Directory('${temporary.path}/output');
    const identity = 'Developer ID Application: Example Release';
    final tasks = DevTasks(
      Directory.current,
      command_contributions: () => const [],
      output: output,
      error_output: errors,
      macos_signing_identity: identity,
    );
    final signing = <String>[];
    final result = await tasks.build(
      output_directory: directory,
      run: (executable, args) async {
        if (args.first == 'build') {
          await Directory('${directory.path}/bundle/bin')
              .create(recursive: true);
          await Directory('${directory.path}/bundle/lib').create();
        } else if (executable == '/usr/bin/codesign') {
          signing.addAll(args);
        } else if (args.singleOrNull == '--help') {
          return ProcessResult(0, 0, '  about   Show product info.\n', '');
        }
        return ProcessResult(0, 0, '', '');
      },
    );
    expect(result, 0, reason: '$errors');
    final app = tasks.production_bundle(directory);
    expect(signing, ['--force', '--deep', '--sign', identity, app.path]);
    final plist = File(
      '${app.path}/Contents/Library/LaunchAgents/nl.ingeniousdev.rudra.host.login.plist',
    );
    expect(
      await plist.readAsString(),
      contains(
        '<key>AssociatedBundleIdentifiers</key>\n  <array><string>nl.ingeniousdev.rudra</string></array>',
      ),
    );
  }, skip: !Platform.isMacOS);

  test(
    'checks every unavailable path and alias using declared availability',
    () async {
      final module = _FixtureModule();
      final tasks = verifier_for(module);
      final calls = <String>[];

      final result = await tasks.verify_production_bundle(
        Directory.current,
        run: (_, arguments) {
          calls.add(arguments.join(' '));
          return _invoke_production(module, arguments);
        },
      );

      expect(result, 0, reason: '$errors');
      expect(output.toString(), startsWith('Production build verified: '));
      expect(errors.toString(), isEmpty);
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
      final tasks = verifier_for(module);

      final result = await tasks.verify_production_bundle(
        Directory.current,
        run: (_, arguments) async => arguments.join(' ') == 'workspace --help'
            ? ProcessResult(0, 0, '  trace     Run trace.', '')
            : _invoke_production(module, arguments),
      );

      expect(result, 1, reason: '$output$errors');
      expect(output.toString(), isEmpty);
      expect(
        errors.toString(),
        contains(
          'Development command listed in production help: workspace trace',
        ),
      );
    },
  );

  test(
    'fails if a hidden alias resolves and stops before dispatching it',
    () async {
      final module = _FixtureModule();
      final tasks = verifier_for(module);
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

      expect(result, 1, reason: '$output$errors');
      expect(output.toString(), isEmpty);
      expect(
        errors.toString(),
        contains('Development command exposed in production: workspace tr'),
      );
      expect(dispatched, isFalse);
    },
  );

  test(
    'fails when rejected help lookup disagrees with command dispatch',
    () async {
      final module = _FixtureModule();
      final tasks = verifier_for(module);

      final result = await tasks.verify_production_bundle(
        Directory.current,
        run: (_, arguments) async => arguments.join(' ') == 'sandbox reset'
            ? ProcessResult(0, 0, '', '')
            : _invoke_production(module, arguments),
      );

      expect(result, 1, reason: '$output$errors');
      expect(output.toString(), isEmpty);
      expect(
        errors.toString(),
        contains(
          'Production did not reject development dispatch: sandbox reset',
        ),
      );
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
  final cli = RudraCli(output: output, error_output: errors)
    ..register_module(module);
  final status = await cli.run(arguments);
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
