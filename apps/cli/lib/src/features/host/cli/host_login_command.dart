import 'package:args/command_runner.dart';

/// Groups the explicit automatic login operations under `rudra host login`.
final class HostLoginCommand extends Command<int> {
  /// Delegates both login commands to [set_login_enabled].
  HostLoginCommand(Future<int> Function(bool enabled) set_login_enabled) {
    addSubcommand(_SetHostLoginCommand(enabled: true, run: set_login_enabled));
    addSubcommand(_SetHostLoginCommand(enabled: false, run: set_login_enabled));
  }

  @override
  String get name => 'login';

  @override
  String get description => 'Manage automatic startup of Rudra Host at login.';
}

/// Validates arguments and delegates one login configuration operation.
final class _SetHostLoginCommand extends Command<int> {
  /// Retains the requested [enabled] state and the host operation [run].
  _SetHostLoginCommand({
    required bool enabled,
    required Future<int> Function(bool enabled) run,
  }) : _enabled = enabled,
       _run = run;

  final bool _enabled;
  final Future<int> Function(bool enabled) _run;

  @override
  String get name => _enabled ? 'enable' : 'disable';

  @override
  String get description =>
      '${_enabled ? 'Enable' : 'Disable'} automatic '
      'startup of Rudra Host at login.';

  @override
  Future<int> run() {
    if (argResults!.rest.isNotEmpty) {
      throw UsageException(
        'Host login $name takes no positional arguments.',
        usage,
      );
    }
    return _run(_enabled);
  }
}
