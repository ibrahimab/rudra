import 'package:args/command_runner.dart';
import 'package:rudra_host/rudra_host.dart';

import '../../../core/cli/command_contribution.dart';
import '../../../core/cli/rudra_exit_code.dart';
import '../../../core/cli/rudra_cli_module.dart';

import 'host_installation_command.dart';
import 'host_login_command.dart';
import 'host_start_command.dart';

/// Registers explicit Rudra host lifecycle and installation commands.
///
/// Host operations and presentation destinations are supplied through
/// dependency injection at the CLI composition boundary.
///
/// Registering declares commands. Executing native host commands requires their
/// documented macOS installation prerequisites.
///
/// Example:
/// ```dart
/// final cli = RudraCli();
/// cli.register_module(
///   HostCliModule(
///     run_host: run_local_host,
///     compose_installation: compose_local_host_installation,
///     output: StringBuffer(),
///     error_output: StringBuffer(),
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
  /// [configure_access] optionally exposes the platform settings action.
  /// [on_installed] presents post-installation guidance after success.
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
    Future<bool> Function()? configure_access,
    void Function()? on_installed,
    required StringSink output,
    required StringSink error_output,
  }) : _run_host = run_host,
       _start_managed = start_managed,
       _stop_managed = stop_managed,
       _set_login_enabled = set_login_enabled,
       _compose_installation = compose_installation,
       _confirm_removal = confirm_removal,
       _configure_access = configure_access,
       _on_installed = on_installed,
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

  /// Explicit platform access setup, independent of lifecycle operations.
  final Future<bool> Function()? _configure_access;

  /// Guidance after a successful explicit installation.
  final void Function()? _on_installed;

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
  Iterable<CommandContribution> get commands {
    final compose_installation = _compose_installation;
    return [
      CommandContribution.group(
        name: 'host',
        description: 'Manage the Rudra host lifecycle and installation.',
        subcommands: [
          CommandContribution(
            name: HostStartCommand.command_name,
            create: () => HostStartCommand(
              run_host: _run_host,
              start_managed: _start_managed,
              output: _output,
              error_output: _error_output,
            ),
          ),
          if (_stop_managed case final stop?)
            CommandContribution(
              name: _HostStopCommand.command_name,
              create: () => _HostStopCommand(stop),
            ),
          if (_set_login_enabled case final configure?)
            host_login_contribution(configure),
          if (_configure_access case final configure?)
            CommandContribution(
              name: _HostAccessCommand.command_name,
              create: () => _HostAccessCommand(configure),
            ),
          if (compose_installation != null)
            for (final kind in HostInstallationCommandKind.values)
              CommandContribution(
                name: kind.name,
                create: () => HostInstallationCommand(
                  kind: kind,
                  compose_installation: compose_installation,
                  confirm: _confirm_removal,
                  on_installed: _on_installed,
                  output: _output,
                  error_output: _error_output,
                ),
              ),
        ],
      ),
    ];
  }
}

/// Dispatches managed shutdown through the host application operation.
final class _HostStopCommand extends Command<int> {
  /// Canonical name within the host group.
  static const command_name = 'stop';

  _HostStopCommand(this._stop);

  final Future<int> Function() _stop;

  @override
  String get name => command_name;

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

/// Opens optional filesystem access setup for an explicit CLI request.
final class _HostAccessCommand extends Command<int> {
  /// Canonical name within the host group.
  static const command_name = 'access';

  /// Borrows the configured platform settings action.
  _HostAccessCommand(this._show);

  /// Returns whether setup is available for this installed host and user.
  final Future<bool> Function() _show;

  /// Stable command name.
  @override
  String get name => command_name;

  /// Describes the optional settings action.
  @override
  String get description =>
      'Show filesystem access setup for the installed host.';

  /// Dispatches setup after validating arguments.
  @override
  Future<int> run() async {
    if (argResults!.rest.isNotEmpty) {
      usageException('Host access does not accept positional arguments.');
    }
    return await _show()
        ? RudraExitCode.success.value
        : RudraExitCode.configuration_error.value;
  }
}
