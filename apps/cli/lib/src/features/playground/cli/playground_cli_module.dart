import 'dart:io';

import '../../../core/cli/command_contribution.dart';
import '../../../core/cli/rudra_cli_module.dart';
import '../../../core/rendering/helpers/terminal_geometry.dart';

import '../../telemetry/presentation/bare_telemetry_renderer.dart';
import '../../telemetry/presentation/telemetry_presentation.dart';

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
///
/// Example
///
/// Register the module in development composition to expose standalone
/// traversal and largest-files experiments. It acquires nothing during
/// registration.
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
          create: () =>
              LargestFilesCommand(output, create_telemetry: _create_telemetry),
        ),
      ],
    ),
  ];

  /// Composes an independent telemetry presentation lifecycle.
  ///
  /// Detects terminal capabilities at the frontend composition boundary.
  /// Redirected output and substituted sinks receive permanent summaries.
  ///
  /// Returns a presentation owning its renderer and observation resources.
  TelemetryPresentation _create_telemetry() {
    final destination = output;

    TerminalGeometry? Function()? geometry;
    Future<void> Function()? flush;

    if (destination is Stdout) {
      flush = () async {
        await destination.flush();
      };

      if (destination.hasTerminal && destination.supportsAnsiEscapes) {
        geometry = () {
          try {
            return TerminalGeometry(
              columns: destination.terminalColumns,
              rows: destination.terminalLines,
            );
          } catch (_) {
            // Terminal dimensions may become unavailable after startup.
            // Treat this as loss of inline rendering capability.
            return null;
          }
        };
      }
    }

    final renderer = BareTelemetryRenderer(
      output: destination,
      terminal_geometry: geometry,
    );

    return TelemetryPresentation(
      renderer: renderer,
      flush: flush,
      release: renderer.close,
    );
  }
}
