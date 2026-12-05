import 'package:args/command_runner.dart';

import '../../../core/cli/command_contribution.dart';

/// Groups the explicit automatic login operations under `rudra host login`.
///
/// Each command delegates its requested setting to [set_login_enabled].
CommandContribution host_login_contribution(
  Future<int> Function(bool enabled) set_login_enabled,
) => CommandContribution.group(
  name: 'login',
  description: 'Manage automatic startup of Rudra Host at login.',
  subcommands: [
    for (final enabled in [true, false])
      CommandContribution(
        name: _SetHostLoginCommand.command_name(enabled),
        create: () =>
            _SetHostLoginCommand(enabled: enabled, run: set_login_enabled),
      ),
  ],
);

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
  String get name => command_name(_enabled);

  /// Canonical name selected by the requested login setting.
  static String command_name(bool enabled) => enabled ? 'enable' : 'disable';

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
