import 'package:args/command_runner.dart';
import 'package:rudra_host/rudra_host.dart';

import '../../../core/cli/rudra_cli_module.dart';

import 'host_installation_command.dart';
import 'host_login_command.dart';
import 'host_start_command.dart';

/// Registers explicit Rudra host lifecycle and installation commands.
///
/// Host operations and presentation destinations are supplied through
/// dependency injection at the CLI composition boundary.
///
/// Example:
/// ```dart
/// cli.register_module(
///   HostCliModule(
///     run_host: run_local_host,
///     set_login_enabled: configure_login,
///     compose_installation: compose_local_host_installation,
///     output: output,
///     error_output: error_output,
///   ),
/// );
/// ```
final class HostCliModule implements RudraCliModule {
  /// Creates a host command contribution.
  ///
  /// [run_host] supplies the configured host execution operation.
  /// [compose_installation] optionally contributes installation operations.
  /// Production composition supplies the native installation factory.
  /// Isolated lifecycle-only composition does not expose installation.
  ///
  /// [start_managed] and [stop_managed] delegate the managed lifecycle.
  /// [set_login_enabled] contributes explicit automatic login commands.
  /// [output] receives lifecycle and installation information.
  /// [error_output] receives execution diagnostics.
  ///
  /// Construction retains dependencies without executing operations.
  const HostCliModule({
    required HostRunOperation run_host,
    Future<int> Function()? start_managed,
    Future<int> Function()? stop_managed,
    Future<int> Function(bool enabled)? set_login_enabled,
    HostInstallationFactory? compose_installation,
    Future<bool> Function(String)? confirm_removal,
    required StringSink output,
    required StringSink error_output,
  }) : _run_host = run_host,
       _start_managed = start_managed,
       _stop_managed = stop_managed,
       _set_login_enabled = set_login_enabled,
       _compose_installation = compose_installation,
       _confirm_removal = confirm_removal,
       _output = output,
       _error_output = error_output;

  /// Injected application-level host execution operation.
  final HostRunOperation _run_host;

  final Future<int> Function()? _start_managed;
  final Future<int> Function()? _stop_managed;

  /// Delegates explicit login changes to the host capability.
  final Future<int> Function(bool enabled)? _set_login_enabled;

  /// Optional explicitly contributed installation application factory.
  final HostInstallationFactory? _compose_installation;

  final Future<bool> Function(String)? _confirm_removal;

  /// Shared destination for host command output.
  final StringSink _output;

  /// Shared destination for host command diagnostics.
  final StringSink _error_output;

  /// Stable identifier of the host command contribution.
  @override
  String get module_id => 'rudra.product.host';

  /// Creates the host command group and its configured commands.
  ///
  /// Registration constructs command objects without executing
  /// host operations or acquiring application resources.
  @override
  Iterable<Command<int>> create_commands() {
    final compose_installation = _compose_installation;

    return [
      _HostCommand(
        commands: [
          HostStartCommand(
            run_host: _run_host,
            start_managed: _start_managed,
            output: _output,
            error_output: _error_output,
          ),
          if (_stop_managed case final stop?) _HostStopCommand(stop),
          if (_set_login_enabled case final configure?)
            HostLoginCommand(configure),
          if (compose_installation != null)
            for (final kind in HostInstallationCommandKind.values)
              HostInstallationCommand(
                kind: kind,
                compose_installation: compose_installation,
                confirm: _confirm_removal,
                output: _output,
                error_output: _error_output,
              ),
        ],
      ),
    ];
  }
}

/// Groups host operations under the `rudra host` namespace.
///
/// Each contributed command owns its argument validation and presentation.
final class _HostCommand extends Command<int> {
  /// Creates a host command group from the supplied [commands].
  ///
  /// Registration performs no application execution.
  _HostCommand({required Iterable<Command<int>> commands}) {
    for (final command in commands) {
      addSubcommand(command);
    }
  }

  /// Top-level identifier of the host command group.
  @override
  String get name => 'host';

  /// Description displayed by the shared CLI help system.
  @override
  String get description => 'Manage the Rudra host lifecycle and installation.';
}

final class _HostStopCommand extends Command<int> {
  _HostStopCommand(this._stop);

  final Future<int> Function() _stop;

  @override
  String get name => 'stop';

  @override
  String get description => 'Gracefully stop the managed Rudra host.';

  @override
  Future<int> run() {
    if (argResults!.rest.isNotEmpty) {
      throw UsageException(
        'Host stop does not accept positional arguments.',
        usage,
      );
    }
    return _stop();
  }
}
