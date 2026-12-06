import 'package:args/command_runner.dart';
import 'package:rudra_cli/rudra_cli.dart';
import 'package:test/test.dart';

/// Exercises command registration, filtering, aliases and collisions without
/// starting feature operations.
void main() {
  test('production never creates unavailable parents or children', () async {
    final created = <String>[];
    final cli = RudraCli()
      ..register_module(_Module('workspace', _commands(created)));

    expect(created, ['status']);
    expect(cli.command_names, containsAll(['workspace', 'ws']));
    expect(cli.command_names, isNot(contains(anyOf('sandbox', 'sb'))));
    expect(await cli.run(['ws', 'status']), 0);
  });

  test(
    'development creates and dispatches both levels, including aliases',
    () async {
      for (final (arguments, expected) in [
        (['ws', 'status'], 0),
        (['ws', 'tr'], 12),
        (['sb', 'reset'], 13),
      ]) {
        final created = <String>[];
        final cli = RudraCli(profile: CliBuildProfile.development)
          ..register_module(_Module('workspace', _commands(created)));

        expect(created, ['status', 'trace', 'sandbox', 'reset']);
        expect(await cli.run(arguments), expected);
      }
    },
  );

  test(
    'production help and dispatch omit unavailable branches and aliases',
    () async {
      for (final arguments in [
        ['sandbox'],
        ['sb', 'reset'],
        ['ws', 'trace'],
        ['workspace', 'tr'],
        ['help', 'sb'],
        ['help', 'ws', 'tr'],
      ]) {
        final errors = StringBuffer();
        final cli = RudraCli(error_output: errors)
          ..register_module(_Module('workspace', _commands([])));
        expect(await cli.run(arguments), RudraExitCode.invalid_usage.value);
        expect(errors.toString(), contains('Could not find a'));
      }

      final root = await _help(CliBuildProfile.production, ['--help']);
      final mixed = await _help(CliBuildProfile.production, ['ws', '--help']);
      final development = await _help(CliBuildProfile.development, [
        'ws',
        '--help',
      ]);
      expect(root, contains('workspace'));
      expect(root, isNot(contains(RegExp(r'\b(sandbox|sb)\b'))));
      expect(mixed, contains('status'));
      expect(mixed, isNot(contains(RegExp(r'\b(trace|tr)\b'))));
      expect(development, contains('trace'));
    },
  );

  test('root help uses the same destination for every entry point', () async {
    final usage = await _help(CliBuildProfile.production, []);
    expect(usage, contains('Usage: rudra <command> [arguments]'));
    expect(usage, contains(RegExp(r'^  workspace +', multiLine: true)));

    for (final arguments in [
      ['-h'],
      ['--help'],
      ['help'],
    ]) {
      expect(await _help(CliBuildProfile.production, arguments), usage);
    }
  });

  test('aliased leaf help uses generated usage and skips execution', () async {
    // Trace returns a nonzero status if executed. All help paths must succeed
    // and display the canonical invocation of the selected command.
    const profile = CliBuildProfile.development;
    final usage = await _help(profile, ['ws', 'tr', '-h']);
    expect(usage, contains('Usage: rudra workspace trace [arguments]'));
    expect(usage, startsWith('Run trace.\n\n'));

    expect(await _help(profile, ['--help', 'ws', 'tr']), usage);
    expect(await _help(profile, ['help', '--', 'ws', 'tr']), usage);
    expect(
      await _help(profile, ['help', 'ws']),
      await _help(profile, ['ws', '--help']),
    );
  });

  test(
    'invalid help keeps parser and lookup diagnostics on the error sink',
    () async {
      for (final (arguments, message) in [
        (['--help', 'ws'], 'Missing subcommand for "rudra ws".'),
        (
          ['help', 'ws', 'missing'],
          'Could not find a subcommand named "missing" for "rudra ws".',
        ),
        (
          ['help', 'ws', 'status', 'extra'],
          'Command "rudra ws status" does not expect a subcommand.',
        ),
      ]) {
        final output = StringBuffer();
        final errors = StringBuffer();
        final cli = RudraCli(output: output, error_output: errors)
          ..register_module(_Module('workspace', _commands([])));

        expect(
          await cli.run(arguments),
          RudraExitCode.invalid_usage.value,
          reason: '$output$errors',
        );
        expect(output.toString(), isEmpty);
        expect(errors.toString(), contains(message));
      }
    },
  );

  test(
    'a product group with only unavailable children still reports usage',
    () async {
      final errors = StringBuffer();
      final cli = RudraCli(error_output: errors)
        ..register_module(
          _Module('mixed', [
            CommandContribution.group(
              name: 'workspace',
              description: 'Manage the workspace.',
              subcommands: [
                CommandContribution(
                  name: 'trace',
                  availability: CommandAvailability.development,
                  create: () => fail('The unavailable child factory ran.'),
                ),
              ],
            ),
          ]),
        );

      expect(
        await cli.run(['workspace', 'trace']),
        RudraExitCode.invalid_usage.value,
      );
      expect(
        errors.toString(),
        contains('Could not find a subcommand named "trace"'),
      );
    },
  );

  test(
    'rejects duplicate module IDs, empty modules and top-level collisions',
    () {
      final cli = RudraCli()
        ..register_module(_Module('first', [_leaf('example')]));
      expect(cli.module_ids, {'first'});
      expect(cli.command_names, contains('example'));

      for (final module in [
        _Module('first', [_leaf('different')]),
        const _Module('empty', []),
        _Module('reserved', [_leaf('help')]),
        _Module('duplicate', [_leaf('different'), _leaf('example')]),
        _Module('alias', [
          _leaf('different', aliases: ['example']),
        ]),
        _Module(' ', [_leaf('different')]),
      ]) {
        expect(() => cli.register_module(module), throwsStateError);
        expect(cli.module_ids, {'first'});
        expect(cli.command_names, isNot(contains('different')));
      }
    },
  );

  test('validates sibling names and aliases before publishing the group', () {
    final cli = RudraCli();
    final group = CommandContribution.group(
      name: 'workspace',
      description: 'Manage the workspace.',
      subcommands: [
        _leaf('trace', aliases: ['tr']),
        _leaf('tr'),
      ],
    );

    expect(
      () => cli.register_module(_Module('bad', [group])),
      throwsStateError,
    );
    expect(cli.command_names, isNot(contains('workspace')));
  });

  test('rejects hidden children that bypass contribution metadata', () {
    final cli = RudraCli();
    final group = CommandContribution(
      name: 'workspace',
      create: () => _Command('workspace')..addSubcommand(_Command('trace')),
    );

    expect(
      () => cli.register_module(_Module('bad', [group])),
      throwsStateError,
    );
    expect(cli.command_names, isNot(contains('workspace')));
  });

  test('rejects a factory whose name or aliases differ from metadata', () {
    final cli = RudraCli();
    final contribution = CommandContribution(
      name: 'workspace',
      create: () => _Command('workspace', aliases: ['ws']),
    );

    expect(
      () => cli.register_module(_Module('bad', [contribution])),
      throwsStateError,
    );
    expect(cli.command_names, isNot(contains('ws')));
  });
}

/// Returns generated help for [arguments] in the selected [profile].
Future<String> _help(CliBuildProfile profile, List<String> arguments) async {
  final output = StringBuffer();
  final errors = StringBuffer();
  final cli = RudraCli(profile: profile, output: output, error_output: errors)
    ..register_module(_Module('workspace', _commands([])));

  expect(
    await cli.run(arguments),
    RudraExitCode.success.value,
    reason: '$errors',
  );
  expect(errors.toString(), isEmpty);
  return output.toString();
}

/// Creates an example tree with a mixed group and a development-only parent.
List<CommandContribution> _commands(List<String> created) => [
  CommandContribution.group(
    name: 'workspace',
    aliases: ['ws'],
    description: 'Manage the workspace.',
    subcommands: [
      _leaf('status', created: created),
      _leaf(
        'trace',
        aliases: ['tr'],
        availability: CommandAvailability.development,
        created: created,
        status: 12,
      ),
    ],
  ),
  _leaf(
    'sandbox',
    aliases: ['sb'],
    availability: CommandAvailability.development,
    created: created,
    subcommands: [_leaf('reset', created: created, status: 13)],
  ),
];

/// Declares a command that records factory use without acquiring resources.
CommandContribution _leaf(
  String name, {
  List<String> aliases = const [],
  List<CommandContribution> subcommands = const [],
  CommandAvailability availability = CommandAvailability.all,
  List<String>? created,
  int status = 0,
}) => CommandContribution(
  name: name,
  aliases: aliases,
  availability: availability,
  subcommands: subcommands,
  create: () {
    created?.add(name);
    return _Command(name, aliases: aliases, status: status);
  },
);

final class _Module implements RudraCliModule {
  const _Module(this.module_id, this.commands);

  @override
  final String module_id;
  @override
  final List<CommandContribution> commands;
}

final class _Command extends Command<int> {
  _Command(this.name, {this.aliases = const [], this.status = 0});

  @override
  final String name;
  @override
  final List<String> aliases;
  final int status;

  @override
  String get description => 'Run $name.';

  @override
  int run() => status;
}
