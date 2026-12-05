import 'package:args/command_runner.dart';

import 'cli_build_profile.dart';

/// Availability of a command and the branch rooted at that command.
///
/// Example
///
/// A product group can declare a development child. In the production profile
/// the registry leaves that child and its aliases out of help and dispatch.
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
/// import 'package:args/command_runner.dart';
/// import 'package:rudra_cli/rudra_cli.dart';
///
/// final class StatusCommand extends Command<int> {
///   @override
///   String get name => 'status';
///
///   @override
///   String get description => 'Show workspace status.';
///
///   @override
///   int run() => 0;
/// }
///
/// void main() {
///   final group = CommandContribution.group(
///     name: 'workspace',
///     description: 'Inspect the workspace.',
///     subcommands: [
///       CommandContribution(name: 'status', create: StatusCommand.new),
///     ],
///   ); // returns: CommandContribution
///   print(group.name); // prints: workspace
/// }
/// ```
final class CommandContribution {
  /// Declares a command factory and, optionally, independently
  /// supplied children.
  ///
  /// [default_subcommand] optionally identifies a direct leaf
  /// subcommand selected when the parent is invoked without
  /// additional arguments.
  ///
  /// Throws [ArgumentError] when the default does not identify
  /// a declared leaf subcommand.
  CommandContribution({
    required this.name,
    required this.create,
    this.availability = CommandAvailability.all,
    Iterable<String> aliases = const [],
    Iterable<CommandContribution> subcommands = const [],
    this.default_subcommand,
  }) : aliases = List.unmodifiable(aliases),
       subcommands = List.unmodifiable(subcommands) {
    final default_name = default_subcommand;

    if (default_name != null &&
        !this.subcommands.any(
          (child) => child.name == default_name && child.subcommands.isEmpty,
        )) {
      throw ArgumentError.value(
        default_name,
        'default_subcommand',
        'Expected a declared leaf subcommand.',
      );
    }
  }

  /// Declares a group whose executable operations belong
  /// to its children.
  ///
  /// [default_subcommand] optionally identifies the leaf operation
  /// selected by a bare invocation of this group.
  ///
  /// Availability restrictions continue to apply to the entire
  /// command branch and its individual children.
  factory CommandContribution.group({
    required String name,
    required String description,
    required Iterable<CommandContribution> subcommands,
    CommandAvailability availability = CommandAvailability.all,
    List<String> aliases = const [],
    String? default_subcommand,
  }) {
    final names = List<String>.unmodifiable(aliases);

    return CommandContribution(
      name: name,
      create: () => _CommandGroup(name, description, names),
      availability: availability,
      aliases: names,
      subcommands: subcommands,
      default_subcommand: default_subcommand,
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

  /// Optional canonical leaf subcommand selected by a bare
  /// invocation of this command.
  ///
  /// The child must be available in the active build profile.
  /// Explicit subcommands, options and help invocations are
  /// unaffected.
  final String? default_subcommand;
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
