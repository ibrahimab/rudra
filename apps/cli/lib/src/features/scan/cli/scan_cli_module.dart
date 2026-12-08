import 'package:rudra_sdk/rudra_sdk.dart';

import '../../../core/cli/command_contribution.dart';
import '../../../core/cli/rudra_cli_module.dart';

import '../../explorer/terminal/explorer_terminal_host.dart';
import 'scan_command.dart';

/// Adds the standalone scan command to every Rudra build profile.
///
/// Example:
/// ```dart
/// // composition supplies an authenticated SDK and create_terminal owns an
/// // invocation-local terminal. The surrounding CLI owns SDK disposal.
/// final module = ScanCliModule(
///   connect: composition.connect, output: stdout, error_output: stderr,
///   create_terminal: create_terminal,
/// );
/// assert(module.commands.single.name == 'scan');
/// ```
final class ScanCliModule implements RudraCliModule {
  /// Borrows connection and terminal factories and the configured output sinks.
  ///
  /// [before_scan] may defer a validated scan for user-directed access setup.
  /// [access_denied_hint] optionally supplies guidance after a typed denial.
  const ScanCliModule({
    required this.connect,
    required this.output,
    required this.error_output,
    required this.create_terminal,
    this.before_scan,
    this.access_denied_hint,
  });

  /// Supplies the connected SDK on demand.
  final Future<RudraSdk> Function() connect;

  /// Destination for report and outcome output.
  final StringSink output;

  /// Destination for sanitized diagnostics.
  final StringSink error_output;

  /// Creates a terminal host for one invocation.
  final ExplorerTerminalHost? Function() create_terminal;

  /// Optional setup callback. True means the user chose to defer scanning.
  final Future<bool> Function(TargetPath)? before_scan;

  /// Local guidance after a permission-denied inspection.
  final String? access_denied_hint;

  /// Stable product feature contribution identifier.
  @override
  String get module_id => 'rudra.product.scan';

  /// Product command contribution with no work performed at registration.
  @override
  Iterable<CommandContribution> get commands => [
    CommandContribution(
      name: ScanCommand.command_name,
      create: () => ScanCommand(
        connect: connect,
        output: output,
        error_output: error_output,
        create_terminal: create_terminal,
        before_scan: before_scan,
        access_denied_hint: access_denied_hint,
      ),
    ),
  ];
}
