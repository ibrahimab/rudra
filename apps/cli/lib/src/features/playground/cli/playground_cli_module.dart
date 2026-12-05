import '../../../core/cli/command_contribution.dart';
import '../../../core/cli/rudra_cli_module.dart';

import 'largest_files_command.dart';
import 'playground_command.dart';

/// Contributes direct SDK experiments to the development CLI.
///
/// All child experiments inherit development-only availability
/// from the playground group.
///
/// The original traversal experiment remains the default operation.
///
/// Example:
/// ```bash
/// ./rudra playground
/// ./rudra playground traversal
/// ./rudra playground largest-files /absolute/path
/// ```
final class PlaygroundCliModule implements RudraCliModule {
  /// Borrows [output] for rendering experiment results.
  ///
  /// Construction performs no filesystem operations.
  const PlaygroundCliModule(this.output);

  /// Destination for formatted experiment results.
  final StringSink output;

  /// Unique module contribution identifier.
  @override
  String get module_id => 'rudra.development.playground';

  /// Declares the available development experiments.
  ///
  /// Command instances are constructed only when the parent
  /// contribution is available in the selected build profile.
  @override
  Iterable<CommandContribution> get commands => [
    CommandContribution.group(
      name: 'playground',
      description: 'Experiment with Rudra SDK capabilities.',
      availability: CommandAvailability.development,
      default_subcommand: PlaygroundCommand.command_name,
      subcommands: [
        CommandContribution(
          name: PlaygroundCommand.command_name,
          create: () => PlaygroundCommand(output),
        ),
        CommandContribution(
          name: LargestFilesCommand.command_name,
          create: () => LargestFilesCommand(output),
        ),
      ],
    ),
  ];
}
