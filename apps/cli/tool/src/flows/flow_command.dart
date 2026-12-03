import 'package:args/command_runner.dart';

import '../dev_tasks.dart';
import 'macos_host_installation_flow.dart';

/// Registers concrete acceptance flows in the development command tree.
final class FlowCommand extends Command<int> {
  /// Registers concrete flows using [tasks] and writes summaries to [output].
  ///
  /// Registration has no filesystem or subprocess side effects.
  /// For example, run rudra flow list to inspect the registered flows.
  FlowCommand(DevTasks tasks, StringSink output) {
    final flows = {
      MacOsHostInstallationFlow.id: MacOsHostInstallationFlow(tasks).run,
    };
    addSubcommand(_ListFlows(flows.keys, output));
    addSubcommand(_RunFlow(flows, output));
  }

  /// Command group identifier used by the development launcher.
  @override
  String get name => 'flow';

  /// Description rendered in development help.
  @override
  String get description => 'List and run development acceptance flows.';
}

/// A registered flow invoked with an explicit scenario and artifact inputs.
/// Returns a process exit status after writing acceptance evidence.
typedef _RunAcceptance = Future<int> Function({
  required MacOsAcceptanceScenario scenario,
  required bool allow_system_changes,
  String? bundle,
  String? retain_in,
  required StringSink output,
});

/// Lists available flow names without starting acceptance.
final class _ListFlows extends Command<int> {
  /// Retains the registered [_names] and the terminal [_output] sink.
  _ListFlows(this._names, this._output);

  /// Available flow names in registration order.
  final Iterable<String> _names;

  /// Destination for user-facing command output.
  final StringSink _output;

  /// Subcommand identifier for discovery.
  @override
  String get name => 'list';

  /// Description rendered for discovery help.
  @override
  String get description => 'List available acceptance flows.';

  /// Prints one name per line and returns zero.
  /// Unexpected positional arguments raise [UsageException].
  @override
  int run() {
    if (argResults!.rest.isNotEmpty) {
      throw UsageException('Expected no flow arguments.', usage);
    }
    _names.forEach(_output.writeln);
    return 0;
  }
}

/// Validates acceptance options at the development command boundary.
final class _RunFlow extends Command<int> {
  /// Registers options for [_flows] and sends summaries to [_output].
  _RunFlow(this._flows, this._output) {
    argParser.addOption(
      'scenario',
      allowed: MacOsAcceptanceScenario.values.map(
        (scenario) => scenario.option,
      ),
      help: 'Select fresh installation, existing installation, or disposable machine removal.',
    );
    argParser.addFlag(
      'allow-system-changes',
      negatable: false,
      help: 'Authorize production host installation and guarded removal.',
    );
    argParser.addOption(
      'bundle',
      help: 'Reuse a retained production build for the macOS flow.',
      valueHelp: 'absolute-directory',
    );
    argParser.addOption(
      'retain-in',
      help: 'Build or copy the artifact under an existing trusted durable directory.',
      valueHelp: 'absolute-directory',
    );
  }

  /// Runnable flows indexed by their exact command identifiers.
  final Map<String, _RunAcceptance> _flows;

  /// Destination for user-facing command output.
  final StringSink _output;

  /// Subcommand identifier for an acceptance invocation.
  @override
  String get name => 'run';

  /// Description rendered for acceptance help.
  @override
  String get description => 'Preflight or execute one acceptance flow.';

  /// Dispatches the selected flow and returns its reported exit status.
  /// Invalid selection or artifact arguments raise [UsageException] before work.
  @override
  Future<int> run() {
    final options = argResults!;
    if (options.rest.length != 1) {
      throw UsageException('Expected one acceptance flow name.', usage);
    }
    final name = options.rest.single;
    final flow = _flows[name];
    if (flow == null)
      throw UsageException('Unknown acceptance flow $name.', usage);
    final selected = options.option('scenario');
    if (selected == null) {
      throw UsageException(
        'Select an acceptance scenario with --scenario.',
        usage,
      );
    }
    final scenario = MacOsAcceptanceScenario.values.singleWhere(
      (scenario) => scenario.option == selected,
    );
    final bundle = _absolute_directory(options.option('bundle'), '--bundle');
    final retain_in = _absolute_directory(
      options.option('retain-in'),
      '--retain-in',
    );
    final authorized = options.flag('allow-system-changes');
    if (scenario == MacOsAcceptanceScenario.existingInstallation &&
        bundle == null) {
      throw UsageException(
        'Existing installation regression requires --bundle.',
        usage,
      );
    }
    if (bundle == null &&
        ((authorized && retain_in == null) ||
            (!authorized && retain_in != null))) {
      throw UsageException(
        authorized
            ? 'Supply --retain-in to build a new artifact, or supply --bundle.'
            : 'A preview can retain an existing artifact supplied with --bundle.',
        usage,
      );
    }
    return flow(
      scenario: scenario,
      allow_system_changes: authorized,
      bundle: bundle,
      retain_in: retain_in,
      output: _output,
    );
  }

  /// Rejects relative paths before allowing artifact operations.
  String? _absolute_directory(String? path, String option) {
    if (path != null && (!path.startsWith('/') || path.contains('\u0000'))) {
      throw UsageException(
        '$option requires an absolute directory path.',
        usage,
      );
    }
    return path;
  }
}
