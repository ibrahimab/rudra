import 'package:args/command_runner.dart';

import 'cli_build_profile.dart';

/// Availability of a command and the branch rooted at that command.
enum CommandAvailability {
  /// Available in every build profile.
  all,

  /// Available only in development builds.
  development;

  /// Whether this command can be registered for [profile].
  bool allows(CliBuildProfile profile) =>
      this == all || profile == CliBuildProfile.development;
}

/// Describes a command independently of its execution dependencies.
///
/// [create] supplies a fresh `package:args` command with the declared [name]
/// and [aliases]. Register children through [subcommands] so the CLI can
/// filter each branch before invoking any of its factories.
///
/// Example:
/// ```dart
/// CommandContribution.group(
///   name: 'workspace',
///   description: 'Inspect the workspace.',
///   subcommands: [
///     CommandContribution(name: 'status', create: StatusCommand.new),
///     CommandContribution(
///       name: 'trace',
///       availability: CommandAvailability.development,
///       create: TraceCommand.new,
///     ),
///   ],
/// );
/// ```
final class CommandContribution {
  /// Declares a command factory and, optionally, independently supplied children.
  CommandContribution({
    required this.name,
    required this.create,
    this.availability = CommandAvailability.all,
    Iterable<String> aliases = const [],
    Iterable<CommandContribution> subcommands = const [],
  }) : aliases = List.unmodifiable(aliases),
       subcommands = List.unmodifiable(subcommands);

  /// Declares a group whose executable operations belong to its children.
  factory CommandContribution.group({
    required String name,
    required String description,
    required Iterable<CommandContribution> subcommands,
    CommandAvailability availability = CommandAvailability.all,
    List<String> aliases = const [],
  }) {
    final names = List<String>.unmodifiable(aliases);
    return CommandContribution(
      name: name,
      create: () => _CommandGroup(name, description, names),
      availability: availability,
      aliases: names,
      subcommands: subcommands,
    );
  }

  /// Canonical name within the immediate parent's namespace.
  final String name;

  /// Alternative dispatch names in the same namespace.
  final List<String> aliases;

  /// Factory called only when this command and all its ancestors are available.
  final Command<int> Function() create;

  /// Availability applied before registration.
  final CommandAvailability availability;

  /// Child contributions in registration order.
  final List<CommandContribution> subcommands;
}

/// Provides usage for a group even when the profile excludes all its children.
final class _CommandGroup extends Command<int> {
  _CommandGroup(this.name, this.description, this.aliases);

  @override
  final String name;
  @override
  final String description;
  @override
  final List<String> aliases;

  @override
  Never run() {
    final path = <String>[name];
    for (var command = parent; command != null; command = command.parent) {
      path.add(command.name);
    }
    path.add(runner!.executableName);

    final group = path.reversed.join(' ');
    final arguments = argResults!.rest;
    if (arguments.isEmpty) usageException('Missing subcommand for "$group".');
    usageException(
      'Could not find a subcommand named "${arguments.first}" for "$group".',
    );
  }
}
