import '../../../core/cli/command_contribution.dart';
import '../../../core/cli/rudra_cli_module.dart';

import 'playground_command.dart';

/// Contributes direct SDK experiments to the development CLI.
///
/// The root command runs the current experiment. Additional experiments can
/// contribute their own factories under the root command's subcommands.
final class PlaygroundCliModule implements RudraCliModule {
  /// Borrows [output] for rendering the experiment.
  const PlaygroundCliModule(this.output);

  /// Destination for formatted experiment results.
  final StringSink output;

  @override
  String get module_id => 'rudra.development.playground';

  @override
  Iterable<CommandContribution> get commands => [
    CommandContribution(
      name: PlaygroundCommand.command_name,
      create: () => PlaygroundCommand(output),
      availability: CommandAvailability.development,
    ),
  ];
}
