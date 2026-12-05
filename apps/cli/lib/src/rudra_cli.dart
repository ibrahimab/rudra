import 'dart:io';

import 'package:args/command_runner.dart';

import 'core/cli/cli_build_profile.dart';
import 'core/cli/command_contribution.dart';
import 'core/cli/rudra_cli_module.dart';
import 'core/cli/rudra_exit_code.dart';

/// Coordinates command registration and execution for Rudra.
///
/// The CLI framework owns a single command runner and manages the
/// lifecycle of registered modules.
///
/// The build profile determines which contributions reach the command runner.
///
/// Registration is allowed only before command execution begins.
///
/// Each instance supports one command invocation.
///
/// Example:
/// ```dart
/// final cli = RudraCli()..register_module(module);
/// final status = await cli.run(['help']);
/// ```
final class RudraCli {
  /// Creates a CLI framework.
  ///
  /// [profile] selects the available command branches.
  /// [error_output] receives usage diagnostics.
  ///
  /// [run_default] optionally handles an invocation without arguments.
  /// [invoke] optionally wraps command dispatch in an invocation lifecycle.
  /// The wrapper is responsible for awaiting the supplied dispatch.
  ///
  /// Construction registers no commands and performs no filesystem operations.
  RudraCli({
    CliBuildProfile profile = CliBuildProfile.production,
    StringSink? error_output,
    Future<int> Function()? run_default,
    Future<int> Function(Future<int> Function() dispatch)? invoke,
  }) : _runner = CommandRunner<int>(
         'rudra',
         'Rudra - Interactive filesystem exploration and cleanup.',
       ),
       _profile = profile,
       _error_output = error_output ?? stderr,
       _run_default = run_default,
       _invoke = invoke;

  /// Underlying argument parser and command dispatcher.
  final CommandRunner<int> _runner;

  /// Availability policy fixed for the lifetime of this runner.
  final CliBuildProfile _profile;

  /// Output destination for usage errors.
  final StringSink _error_output;

  /// Optional application behavior for an invocation without arguments.
  final Future<int> Function()? _run_default;

  /// Optional application-owned invocation lifecycle.
  final Future<int> Function(Future<int> Function() dispatch)? _invoke;

  /// Identifiers of registered modules.
  final Set<String> _module_ids = <String>{};

  /// Original module contributions, including any filtered branches.
  final _contributions = <CommandContribution>[];

  /// Tracks whether execution has started.
  bool _has_started = false;

  /// Returns an immutable set of registered command names.
  Set<String> get command_names =>
      Set<String>.unmodifiable(_runner.commands.keys);

  /// Returns an immutable set of registered module identifiers.
  Set<String> get module_ids => Set<String>.unmodifiable(_module_ids);

  /// Returns the declared command tree for independent bundle verification.
  List<CommandContribution> get command_contributions =>
      List.unmodifiable(_contributions);

  /// Registers the available commands contributed by [module].
  ///
  /// Validates the module identifier, command names, and aliases
  /// before modifying the command registry.
  ///
  /// Throws [StateError] if:
  /// - Execution has already started.
  /// - The module identifier is blank or duplicated.
  /// - The module contributes no commands.
  /// - A command name or alias conflicts with an existing name.
  ///
  /// Registration must not perform destructive operations.
  void register_module(RudraCliModule module) {
    if (_has_started) {
      throw StateError('Cannot register modules after execution has started.');
    }

    final module_id = module.module_id;

    if (module_id.trim().isEmpty) {
      throw StateError('Module identifiers must not be blank.');
    }

    if (_module_ids.contains(module_id)) {
      throw StateError('Module already registered: $module_id');
    }

    final contributions = module.commands.toList(growable: false);
    if (contributions.isEmpty) {
      throw StateError('Module has no commands: $module_id');
    }

    // Validate and build the entire active tree before changing the runner.
    final commands = _create_commands(contributions, _runner.commands.keys);
    for (final command in commands) {
      _runner.addCommand(command);
    }

    _contributions.addAll(contributions);
    _module_ids.add(module_id);
  }

  /// Builds available siblings and recurses only into available branches.
  List<Command<int>> _create_commands(
    Iterable<CommandContribution> contributions,
    Iterable<String> registered_names,
  ) {
    final names = registered_names.toSet();
    return [
      for (final contribution in contributions)
        if (contribution.availability.allows(_profile))
          _create_command(contribution, names),
    ];
  }

  /// Validates metadata, then attaches the filtered children through args.
  Command<int> _create_command(
    CommandContribution contribution,
    Set<String> occupied_names,
  ) {
    for (final name in [contribution.name, ...contribution.aliases]) {
      if (name.trim().isEmpty) {
        throw StateError('Command names and aliases must not be blank.');
      }
      if (!occupied_names.add(name)) {
        throw StateError('Duplicate command name or alias: $name');
      }
    }

    final command = contribution.create();
    if (command.name != contribution.name ||
        command.aliases.length != contribution.aliases.length ||
        !command.aliases.toSet().containsAll(contribution.aliases)) {
      throw StateError(
        'Command does not match its contribution: ${contribution.name}',
      );
    }
    if (command.subcommands.isNotEmpty ||
        command.argParser.commands.isNotEmpty) {
      throw StateError(
        'Declare subcommands through the contribution: ${contribution.name}',
      );
    }

    for (final subcommand in _create_commands(
      contribution.subcommands,
      const [],
    )) {
      command.addSubcommand(subcommand);
    }
    return command;
  }

  /// Executes a single CLI invocation.
  ///
  /// When [arguments] are empty, uses the configured default operation
  /// if one is supplied. Returns the resulting application exit status.
  ///
  /// Explicit commands continue through the existing
  /// CommandRunner dispatch mechanism.
  ///
  /// Usage errors return [RudraExitCode.invalid_usage].
  ///
  /// Unexpected errors propagate to the caller.
  ///
  /// An instance cannot be executed more than once.
  ///
  /// Throws [StateError] for repeated invocation.
  ///
  /// No filesystem modifications are performed by dispatch.
  Future<int> run(List<String> arguments) async {
    if (_has_started) {
      throw StateError('CLI instance already executed.');
    }

    _has_started = true;

    final invoke = _invoke;
    return invoke == null
        ? _dispatch(arguments)
        : invoke(() => _dispatch(arguments));
  }

  /// Parses [arguments], dispatches the command and translates usage errors.
  Future<int> _dispatch(List<String> arguments) async {
    try {
      final run_default = _run_default;
      if (arguments.isEmpty && run_default != null) {
        return await run_default();
      }
      final result = await _runner.run(arguments);
      return result ?? RudraExitCode.success.value;
    } on UsageException catch (error) {
      _error_output.writeln(error);
      return RudraExitCode.invalid_usage.value;
    }
  }
}
