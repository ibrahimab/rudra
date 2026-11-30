import 'package:args/command_runner.dart';

import '../dev_tasks.dart';
import 'macos_host_installation_flow.dart';

/// Registers concrete acceptance flows in the development command tree.
final class FlowCommand extends Command<int> {
  FlowCommand(DevTasks tasks, StringSink output) {
    final flows = {
      MacOsHostInstallationFlow.id: MacOsHostInstallationFlow(tasks).run,
    };
    addSubcommand(_ListFlows(flows.keys, output));
    addSubcommand(_RunFlow(flows, output));
  }

  @override
  String get name => 'flow';

  @override
  String get description => 'List and run development acceptance flows.';
}

typedef _RunAcceptance = Future<int> Function({
  required bool allow_system_changes,
  String? bundle,
  required StringSink output,
});

final class _ListFlows extends Command<int> {
  _ListFlows(this._names, this._output);

  final Iterable<String> _names;
  final StringSink _output;

  @override
  String get name => 'list';

  @override
  String get description => 'List available acceptance flows.';

  @override
  int run() {
    if (argResults!.rest.isNotEmpty) {
      throw UsageException('Expected no flow arguments.', usage);
    }
    _names.forEach(_output.writeln);
    return 0;
  }
}

final class _RunFlow extends Command<int> {
  _RunFlow(this._flows, this._output) {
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
  }

  final Map<String, _RunAcceptance> _flows;
  final StringSink _output;

  @override
  String get name => 'run';

  @override
  String get description => 'Preflight or execute one acceptance flow.';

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
    final bundle = options.option('bundle');
    if (bundle != null &&
        (!bundle.startsWith('/') || bundle.contains('\u0000'))) {
      throw UsageException('The bundle path must be absolute.', usage);
    }
    return flow(
      allow_system_changes: options.flag('allow-system-changes'),
      bundle: bundle,
      output: _output,
    );
  }
}
