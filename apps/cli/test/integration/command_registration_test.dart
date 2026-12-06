import 'package:args/command_runner.dart';
import 'package:rudra_cli/rudra_cli.dart';
import 'package:rudra_cli/rudra_cli_composition.dart';
import 'package:test/test.dart';

/// Verifies production application registration and its invocation lifecycle.
void main() {
  group('RudraCli production composition', () {
    test('registers product commands', () {
      final cli = compose_cli();

      expect(cli.command_names, contains('about'));
      expect(cli.module_ids, contains('rudra.product.about'));
    });

    test('excludes development commands', () {
      final cli = compose_cli();

      for (final name in [
        'test',
        'check',
        'analyze',
        'format',
        'generate',
        'migrate',
        'build',
        'verify',
        'flow',
        'playground',
      ]) {
        expect(
          cli.command_names.contains(name),
          isFalse,
          reason: '$name must not be registered in production.',
        );
      }
    });

    test('executes product commands through injected output', () async {
      final output = StringBuffer();
      final errors = StringBuffer();

      final cli = compose_cli(output: output, error_output: errors);

      // Application composition must not render eagerly.
      expect(output.toString(), isEmpty);

      final status = await cli.run(['about']);

      expect(status, RudraExitCode.success.value);

      expect(
        output.toString(),
        'Rudra - User-directed filesystem exploration.\n',
      );

      expect(errors.toString(), isEmpty);
    });

    test('maps invalid arguments to a typed exit code', () async {
      final diagnostics = StringBuffer();

      final cli = compose_cli(error_output: diagnostics);

      final status = await cli.run(['--invalid-option']);

      expect(status, RudraExitCode.invalid_usage.value);
      expect(diagnostics.isNotEmpty, isTrue);
    });
  });

  group('RudraCli invocation lifecycle', () {
    test('prevents registration after execution', () async {
      final output = StringBuffer();
      final errors = StringBuffer();
      final cli = compose_cli(output: output, error_output: errors);

      expect(
        await cli.run(['about']),
        RudraExitCode.success.value,
        reason: '$errors',
      );

      expect(
        () => cli.register_module(const _StubModule('late', 'late-command')),
        throwsStateError,
      );
    });

    test('prevents executing an instance twice', () async {
      final output = StringBuffer();
      final errors = StringBuffer();
      final cli = compose_cli(output: output, error_output: errors);

      expect(
        await cli.run(['about']),
        RudraExitCode.success.value,
        reason: '$errors',
      );

      await expectLater(cli.run(['about']), throwsStateError);
    });
  });
}

/// Provides a minimal test module with a configurable command name.
final class _StubModule implements RudraCliModule {
  /// Creates a module used exclusively by registration tests.
  const _StubModule(this.module_id, this.command_name);

  /// Identifier supplied by the test.
  @override
  final String module_id;

  /// Name of the command supplied by the test.
  final String command_name;

  /// Creates a harmless command with the requested name.
  @override
  Iterable<CommandContribution> get commands => [
    CommandContribution(
      name: command_name,
      create: () => _StubCommand(command_name),
    ),
  ];
}

/// Harmless command used to test registration and dispatch.
final class _StubCommand extends Command<int> {
  /// Creates a command with the supplied name.
  _StubCommand(this.name);

  /// Configurable command identifier.
  @override
  final String name;

  /// Description displayed by generated help.
  @override
  String get description => 'A test command.';

  /// Returns success without performing filesystem operations.
  @override
  int run() => RudraExitCode.success.value;
}
