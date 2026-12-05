import 'package:args/command_runner.dart';
import 'package:rudra_cli/rudra_cli.dart';
import 'package:test/test.dart';

/// Verifies that default subcommand selection preserves help and build-profile
/// restrictions.
void main() {
  group('Default subcommands', () {
    test('bare group invocation selects its default child', () async {
      final executions = <String>[];

      final cli = create_cli(executions);

      final status = await cli.run(['experiment']);

      expect(status, RudraExitCode.success.value);
      expect(executions, ['default']);
    });

    test('explicit default invocation remains supported', () async {
      final executions = <String>[];

      final cli = create_cli(executions);

      final status = await cli.run(['experiment', 'default']);

      expect(status, RudraExitCode.success.value);
      expect(executions, ['default']);
    });

    test('explicit alternative child overrides the default', () async {
      final executions = <String>[];

      final cli = create_cli(executions);

      final status = await cli.run(['experiment', 'alternative']);

      expect(status, RudraExitCode.success.value);
      expect(executions, ['alternative']);
    });

    test('unknown children are not replaced by the default', () async {
      final executions = <String>[];

      final cli = create_cli(executions);

      final status = await cli.run(['experiment', 'unknown']);

      expect(status, RudraExitCode.invalid_usage.value);
      expect(executions, isEmpty);
    });

    test('help does not execute the default operation', () async {
      final executions = <String>[];

      final cli = create_cli(executions);

      final status = await cli.run(['experiment', '--help']);

      expect(status, RudraExitCode.success.value);
      expect(executions, isEmpty);
    });

    test('default child must be available in the active profile', () async {
      final executions = <String>[];

      final cli = create_cli(executions, profile: CliBuildProfile.production);

      final status = await cli.run(['experiment']);

      expect(status, RudraExitCode.invalid_usage.value);
      expect(executions, isEmpty);
    });

    test('available alternative remains executable in production', () async {
      final executions = <String>[];

      final cli = create_cli(executions, profile: CliBuildProfile.production);

      final status = await cli.run(['experiment', 'alternative']);

      expect(status, RudraExitCode.success.value);
      expect(executions, ['alternative']);
    });

    test('rejects undeclared default subcommands', () {
      expect(
        () => CommandContribution.group(
          name: 'experiment',
          description: 'Fixture experiment.',
          subcommands: [],
          default_subcommand: 'missing',
        ),
        throwsArgumentError,
      );
    });

    test('rejects branch commands as defaults', () {
      expect(
        () => CommandContribution.group(
          name: 'experiment',
          description: 'Fixture experiment.',
          default_subcommand: 'branch',
          subcommands: [
            CommandContribution.group(
              name: 'branch',
              description: 'Nested fixture branch.',
              subcommands: [
                CommandContribution(
                  name: 'leaf',
                  create: () => _Command('leaf', []),
                ),
              ],
            ),
          ],
        ),
        throwsArgumentError,
      );
    });
  });
}

/// Creates an isolated CLI recording command [executions].
///
/// [profile] determines availability of the default operation.
///
/// Returns an independently executable CLI instance.
RudraCli create_cli(
  List<String> executions, {
  CliBuildProfile profile = CliBuildProfile.development,
}) {
  return RudraCli(profile: profile, error_output: StringBuffer())
    ..register_module(_Module(executions));
}

/// Supplies a command group with one development-only default.
final class _Module implements RudraCliModule {
  /// Creates a fixture module recording [executions].
  _Module(this.executions);

  /// Borrowed execution evidence collection.
  final List<String> executions;

  @override
  String get module_id => 'fixture.default-subcommand';

  @override
  Iterable<CommandContribution> get commands => [
    CommandContribution.group(
      name: 'experiment',
      description: 'Fixture experiment.',
      default_subcommand: 'default',
      subcommands: [
        CommandContribution(
          name: 'default',
          availability: CommandAvailability.development,
          create: () => _Command('default', executions),
        ),
        CommandContribution(
          name: 'alternative',
          create: () => _Command('alternative', executions),
        ),
      ],
    ),
  ];
}

/// Records the execution of a fixture command.
final class _Command extends Command<int> {
  /// Creates a command identified by [name].
  ///
  /// [executions] receives evidence of successful dispatch.
  _Command(this.name, this.executions);

  @override
  final String name;

  /// Borrowed execution evidence collection.
  final List<String> executions;

  @override
  String get description => 'Fixture operation.';

  /// Records dispatch and returns a successful process status.
  @override
  int run() {
    executions.add(name);

    return RudraExitCode.success.value;
  }
}
