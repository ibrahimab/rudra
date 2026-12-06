import 'dart:io';

import 'package:args/args.dart';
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
/// Generated help and usage diagnostics have independent output destinations.
/// Feature commands receive their presentation dependencies from composition.
///
/// Registration is allowed only before command execution begins.
///
/// Each instance supports one command invocation.
///
/// Example:
/// ```dart
/// import 'package:rudra_cli/rudra_cli.dart';
/// import 'package:rudra_cli/src/features/about/cli/about_cli_module.dart';
///
/// Future<void> main() async {
///   final output = StringBuffer();
///   final module = AboutCliModule.product(output: output); // returns: AboutCliModule
///
///   final cli = RudraCli(output: output)..register_module(module); // returns: RudraCli
///   final status = await cli.run(['help']); // returns: 0
///   assert(output.toString().contains('  about ')); // expected: true
/// }
/// ```
final class RudraCli {
  /// Creates a CLI framework.
  ///
  /// [profile] selects the available command branches.
  /// [output] receives generated help and defaults to [stdout].
  /// [error_output] receives usage diagnostics and defaults to [stderr].
  ///
  /// [run_default] optionally handles an invocation without arguments.
  /// [invoke] optionally wraps command dispatch in an invocation lifecycle.
  /// The wrapper is responsible for awaiting the supplied dispatch.
  ///
  /// Construction registers no commands and performs no filesystem operations.
  RudraCli({
    CliBuildProfile profile = CliBuildProfile.production,
    StringSink? output,
    StringSink? error_output,
    Future<int> Function()? run_default,
    Future<int> Function(Future<int> Function() dispatch)? invoke,
  }) : _runner = _RudraCommandRunner(output ?? stdout),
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
    // Freeze command registration once execution begins so the
    // parser and declared contribution tree remain consistent
    // throughout the invocation.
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

    // Materialize the module's declarations once so validation,
    // command construction and retained metadata use the same
    // contribution collection.
    final contributions = module.commands.toList(growable: false);

    if (contributions.isEmpty) {
      throw StateError('Module has no commands: $module_id');
    }

    // Validate and build the entire active tree before changing
    // the runner. A contribution validation failure must not
    // leave partially registered commands.
    final commands = _create_commands(contributions, _runner.commands.keys);

    for (final command in commands) {
      _runner.addCommand(command);
    }

    // Preserve the original declarations, including unavailable
    // branches, so independent production verification can inspect
    // the intended command surface rather than only registered commands.
    _contributions.addAll(contributions);
    _module_ids.add(module_id);
  }

  /// Constructs the available commands from [contributions].
  ///
  /// [registered_names] supplies command names and aliases already
  /// occupying the current command namespace.
  ///
  /// Returns the constructed commands in contribution order.
  ///
  /// Unavailable contributions are excluded before their factories
  /// are invoked, including their entire descendant branches.
  ///
  /// Throws [StateError] when an available contribution conflicts
  /// with the current namespace or its factory violates its declaration.
  List<Command<int>> _create_commands(
    Iterable<CommandContribution> contributions,
    Iterable<String> registered_names,
  ) {
    // Reserve existing names in a local collection shared by sibling
    // construction. Validation does not modify the command runner.
    final names = registered_names.toSet();

    // Availability must be evaluated before command construction.
    // Unavailable branches must not acquire execution dependencies
    // through their factories or descendant factories.
    return [
      for (final contribution in contributions)
        if (contribution.availability.allows(_profile))
          _create_command(contribution, names),
    ];
  }

  /// Constructs a command from [contribution].
  ///
  /// [occupied_names] identifies the names and aliases already
  /// reserved within the current command namespace.
  ///
  /// Reserves the contribution's names, validates its factory result
  /// and recursively constructs its available children.
  ///
  /// Returns the constructed command and its registered descendants.
  ///
  /// Throws [StateError] when command metadata is invalid,
  /// names conflict or the factory violates its declaration.
  Command<int> _create_command(
    CommandContribution contribution,
    Set<String> occupied_names,
  ) {
    // Canonical names and aliases share the same namespace.
    // Reserve every spelling before invoking the command factory.
    for (final name in [contribution.name, ...contribution.aliases]) {
      if (name.trim().isEmpty) {
        throw StateError('Command names and aliases must not be blank.');
      }

      if (!occupied_names.add(name)) {
        throw StateError('Duplicate command name or alias: $name');
      }
    }

    final command = contribution.create();

    // The contribution is the authoritative declaration of the
    // command surface. A factory must not introduce names or
    // aliases that were absent during availability and validation.
    if (command.name != contribution.name ||
        command.aliases.length != contribution.aliases.length ||
        !command.aliases.toSet().containsAll(contribution.aliases)) {
      throw StateError(
        'Command does not match its contribution: ${contribution.name}',
      );
    }

    // Reject independently registered children because they would
    // bypass contribution-based availability filtering and
    // production command-surface verification.
    if (command.subcommands.isNotEmpty ||
        command.argParser.commands.isNotEmpty) {
      throw StateError(
        'Declare subcommands through the contribution: ${contribution.name}',
      );
    }

    // Each parent introduces an independent command namespace.
    // Child names therefore do not conflict with names belonging
    // to other parents.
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
  /// No filesystem modifications are performed by dispatch itself.
  Future<int> run(List<String> arguments) async {
    if (_has_started) {
      throw StateError('CLI instance already executed.');
    }

    // Establish invocation ownership before calling application
    // behavior, preventing reentrant or concurrent execution.
    _has_started = true;

    final invoke = _invoke;

    // Application composition may wrap dispatch to manage resources
    // such as SDK connectivity without making the CLI framework
    // responsible for those resources.
    return invoke == null
        ? _dispatch(arguments)
        : invoke(() => _dispatch(arguments));
  }

  /// Dispatches [arguments] through the configured CLI behavior.
  ///
  /// An empty invocation may select the application-level default.
  ///
  /// An explicitly declared default subcommand may expand a bare
  /// command-path invocation before argument parsing.
  ///
  /// Returns the resulting process exit status.
  ///
  /// Usage errors are rendered to the configured diagnostic output
  /// and translated to [RudraExitCode.invalid_usage].
  ///
  /// Unexpected execution failures propagate.
  Future<int> _dispatch(List<String> arguments) async {
    try {
      final run_default = _run_default;

      // The application-level default applies only when no command
      // arguments were supplied. It is independent of defaults
      // declared within individual command contributions.
      if (arguments.isEmpty && run_default != null) {
        return await run_default();
      }

      // Expand declared default subcommands without replacing
      // the argument parser or its normal command resolution.
      final result = await _runner.run(_resolve_default_subcommand(arguments));

      return result ?? RudraExitCode.success.value;
    } on UsageException catch (error) {
      // Translate parser and command usage failures at the CLI
      // boundary. Other failures retain their original semantics.
      _error_output.writeln(error);
      return RudraExitCode.invalid_usage.value;
    }
  }

  /// Resolves an explicitly declared default leaf subcommand.
  ///
  /// [arguments] supplies the original invocation arguments.
  ///
  /// Returns an expanded argument collection only when the complete
  /// invocation identifies an available command branch declaring
  /// an available default child.
  ///
  /// Explicit operations, options, help invocations and unresolved
  /// arguments remain unchanged for the existing argument parser.
  ///
  /// Does not invoke command factories or acquire execution resources.
  List<String> _resolve_default_subcommand(List<String> arguments) {
    final contribution = _resolve_contribution(arguments);
    final default_name = contribution?.default_subcommand;

    // An unresolved invocation or a contribution without a default
    // must continue through normal argument parsing unchanged.
    if (contribution == null || default_name == null) {
      return arguments;
    }

    // The parent may be available while its default child is not.
    // Revalidate the child's availability before expanding the
    // invocation to prevent bypassing the active build profile.
    final available = contribution.subcommands.any(
      (child) =>
          child.name == default_name && child.availability.allows(_profile),
    );

    if (!available) {
      return arguments;
    }

    return [...arguments, default_name];
  }

  /// Resolves an exact command path from [arguments].
  ///
  /// Traverses the declared contribution tree using canonical
  /// command names and aliases.
  ///
  /// Returns the final available contribution when every argument
  /// identifies a command at its corresponding namespace level.
  ///
  /// Returns null when arguments are empty, a path component
  /// cannot be resolved or an applicable contribution is unavailable
  /// in the active build profile.
  ///
  /// This method does not parse command options, invoke factories
  /// or acquire execution resources.
  ///
  /// For a production invocation, a development-only parent excludes its entire
  /// subtree before any factory in that branch can run.
  CommandContribution? _resolve_contribution(List<String> arguments) {
    var siblings = _contributions;

    CommandContribution? selected;

    // Begin at the root namespace and resolve each argument
    // against the available contributions at the current level.
    for (final argument in arguments) {
      selected = null;

      for (final contribution in siblings) {
        // Original contribution metadata includes unavailable
        // branches. Apply the same availability policy used
        // during command registration.
        if (!contribution.availability.allows(_profile)) {
          continue;
        }

        // Canonical names and aliases resolve to the same
        // underlying command contribution.
        if (contribution.name == argument ||
            contribution.aliases.contains(argument)) {
          selected = contribution;
          break;
        }
      }

      // Every argument must belong to the exact command path.
      // Options, positional operands and unknown command names
      // are left to the normal argument parser.
      if (selected == null) {
        return null;
      }

      // Continue within the selected parent's namespace.
      // Unrelated sibling branches must not participate in
      // resolution of subsequent arguments.
      siblings = selected.subcommands;
    }

    return selected;
  }
}

/// Routes generated `args` help to the invocation's presentation sink.
final class _RudraCommandRunner extends CommandRunner<int> {
  _RudraCommandRunner(this._output)
    : super('rudra', 'Rudra - Interactive filesystem exploration and cleanup.');

  final StringSink _output;

  @override
  void printUsage() => _output.writeln(usage);

  @override
  Future<int?> runCommand(ArgResults top_level_results) async {
    // The runner's printUsage hook covers root help. Command.printUsage has
    // its own print implementation, so route command help using its usage text.
    final command = _help_target(top_level_results);
    if (command != null) {
      _output.writeln(command.usage);
      return null;
    }

    return super.runCommand(top_level_results);
  }

  /// Finds the registered target of a successfully parsed help request.
  ///
  /// All other paths go to `args`, including incomplete groups and invalid
  /// built-in help lookups, so they retain its dispatch and diagnostics.
  Command<int>? _help_target(ArgResults top_level_results) {
    var siblings = commands;

    for (
      var child = top_level_results.command;
      child != null;
      child = child.command
    ) {
      final command = siblings[child.name]!;
      if (child.options.contains('help') && child.flag('help')) return command;

      if (command.subcommands.isEmpty) {
        if (top_level_results.flag('help')) return command;
        if (identical(command, commands['help'])) {
          return _lookup_help_path(child.rest);
        }
        return null;
      }

      siblings = command.subcommands;
    }

    return null;
  }

  /// Resolves the built-in help command's positional operands, including aliases.
  Command<int>? _lookup_help_path(List<String> path) {
    var siblings = commands;
    Command<int>? command;
    for (final name in path) {
      command = siblings[name];
      if (command == null) return null;
      siblings = command.subcommands;
    }
    return command;
  }
}
