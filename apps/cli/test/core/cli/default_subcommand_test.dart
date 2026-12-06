import 'package:args/command_runner.dart';
import 'package:rudra_cli/rudra_cli.dart';
import 'package:test/test.dart';

/// Verifies that default subcommand selection preserves help and build-profile
/// restrictions.
void main() {
  group('Default subcommands', () {
    late StringBuffer output;
    late StringBuffer errors;

    setUp(() {
      output = StringBuffer();
      errors = StringBuffer();
    });

    /// Creates an isolated CLI recording command [executions].
    ///
    /// [profile] determines availability of the default operation.
    /// Returns an independently executable CLI instance.
    RudraCli create_cli(
      List<String> executions, {
      CliBuildProfile profile = CliBuildProfile.development,
    }) =>
        RudraCli(profile: profile, output: output, error_output: errors)
          ..register_module(_Module(executions));

    test('bare group invocation selects its default child', () async {
      final executions = <String>[];

      final cli = create_cli(executions);

      final status = await cli.run(['experiment']);

      expect(status, RudraExitCode.success.value);
      expect(executions, ['default']);
      expect(output.toString(), isEmpty);
      expect(errors.toString(), isEmpty);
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
      expect(output.toString(), isEmpty);
      expect(
        errors.toString(),
        contains('Could not find a subcommand named "unknown"'),
      );
    });

    test(
      'help lists available children without executing the default',
      () async {
        final executions = <String>[];

        final cli = create_cli(executions);

        final status = await cli.run(['experiment', '--help']);

        expect(status, RudraExitCode.success.value);
        expect(executions, isEmpty);
        expect(errors.toString(), isEmpty);
        expect(
          output.toString(),
          allOf(
            contains('Usage: rudra experiment <subcommand> [arguments]'),
            contains('Available subcommands:'),
            contains(
              RegExp(r'^  alternative +Fixture operation\.$', multiLine: true),
            ),
            contains(
              RegExp(r'^  default +Fixture operation\.$', multiLine: true),
            ),
          ),
        );
      },
    );

    test('default child must be available in the active profile', () async {
      final executions = <String>[];

      final cli = create_cli(executions, profile: CliBuildProfile.production);

      final status = await cli.run(['experiment']);

      expect(status, RudraExitCode.invalid_usage.value);
      expect(executions, isEmpty);
      expect(output.toString(), isEmpty);
      expect(
        errors.toString(),
        contains('Missing subcommand for "rudra experiment"'),
      );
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
