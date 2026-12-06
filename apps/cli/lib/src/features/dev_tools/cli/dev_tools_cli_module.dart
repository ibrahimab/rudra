import '../../../core/cli/command_contribution.dart';
import '../../../core/cli/rudra_cli_module.dart';
import '../application/dev_tasks.dart';

import 'check_command.dart';
import 'dev_command.dart';
import 'test_command.dart';
import 'verify_command.dart';

/// Contributes workspace quality, source generation and build commands.
///
/// A development invocation supplies its checkout’s [DevTasks] to expose
/// workspace check, test and build commands. Production registration filters
/// those contributions.
///
/// `tasks` is the checkout's DevTasks from development CLI composition.
///
/// Example:
/// ```dart
/// final cli = RudraCli(profile: CliBuildProfile.development);
/// cli.register_module(DevToolsCliModule(tasks));
/// await cli.run(['verify', '--help']);
/// ```
final class DevToolsCliModule implements RudraCliModule {
  /// Retains [_tasks] for the registered commands.
  const DevToolsCliModule(this._tasks);

  final DevTasks _tasks;

  /// Stable registration identifier for workspace tools.
  @override
  String get module_id => 'rudra.development.tools';

  /// Development-only workspace command descriptors built around the borrowed
  /// task runner.
  @override
  Iterable<CommandContribution> get commands => [
    CommandContribution(
      name: CheckCommand.command_name,
      create: () => CheckCommand(_tasks),
      availability: CommandAvailability.development,
    ),
    CommandContribution(
      name: VerifyCommand.command_name,
      create: () => VerifyCommand(_tasks),
      availability: CommandAvailability.development,
    ),
    CommandContribution(
      name: TestCommand.command_name,
      create: () => TestCommand(_tasks),
      availability: CommandAvailability.development,
    ),
    _task('analyze', 'Run static analysis.', _tasks.analyze),
    _task('format', 'Format repository Dart source files.', _tasks.format),
    _task(
      'generate',
      'Generate Drift sources and verify the workspace.',
      _tasks.generate,
    ),
    _task(
      'migrate',
      'Generate Drift migrations and verify the workspace.',
      _tasks.migrate,
    ),
    _task('build', 'Build and verify the production executable.', _tasks.build),
  ];

  /// Declares a development command that delegates to a single workspace task.
  CommandContribution _task(
    String name,
    String description,
    Future<int> Function() action,
  ) => CommandContribution(
    name: name,
    create: () =>
        DevCommand(name: name, description: description, action: action),
    availability: CommandAvailability.development,
  );
}
