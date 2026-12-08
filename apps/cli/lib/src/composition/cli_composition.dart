import 'dart:io';

import 'package:rudra_host/rudra_host.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';

import '../core/cli/cli_build_profile.dart';
import '../core/cli/rudra_exit_code.dart';

import '../features/about/cli/about_cli_module.dart';
import '../features/acceptance/cli/acceptance_cli_module.dart';
import '../features/dev_tools/application/dev_tasks.dart';
import '../features/dev_tools/cli/dev_tools_cli_module.dart';
import '../features/explorer/application/explorer_action_registry.dart';
import '../features/explorer/cli/explorer_cli_composition.dart';
import '../features/explorer/terminal/explorer_terminal_host.dart';
import '../features/explorer/terminal/dart_explorer_terminal_host.dart';
import '../features/scan/cli/scan_cli_module.dart';
import '../features/filesystem/cli/filesystem_cli_module.dart';
import '../features/host/cli/host_cli_module.dart';
import '../features/host/access/host_access_setup.dart';
import '../features/playground/cli/playground_cli_module.dart';
import '../features/welcome/composition/welcome_composition.dart';
import '../features/workflow/cli/workflow_cli_module.dart';
import '../features/workflow/explorer/workflow_explorer_contribution.dart';

import '../rudra_cli.dart';

import 'product_sdk_composition.dart';

/// Assembles Rudra features for the immutable CLI build profile.
///
/// [sdk_composition] optionally supplies an isolated SDK, starting directory
/// and endpoint. [output] receives user-facing presentation, including generated
/// help, and defaults to [stdout]. [error_output] receives diagnostics and
/// defaults to [stderr]. [explorer_terminal_host_factory] optionally supplies
/// Explorer's terminal, which owns interactive output. [scan_terminal_host_factory]
/// supplies the same terminal contract for interactive scan results in tests.
/// [confirm_host_action] and [start_host] support isolated CLI composition.
/// [access_setup] optionally substitutes the native local access setup flow.
///
/// The CLI owns its connected SDK lifecycle. Connection establishment
/// occurs on demand after argument validation. SDK disposal runs after command
/// completion, including interactive terminal restoration.
///
/// Example:
/// ```dart
/// final output = StringBuffer();
/// final cli = compose_cli(output: output); // returns: RudraCli
/// final status = await cli.run(['--help']); // returns: 0
/// assert(output.toString().startsWith('Rudra - '));
/// ```
RudraCli compose_cli({
  StringSink? output,
  StringSink? error_output,
  ProductSdkComposition? sdk_composition,
  ExplorerTerminalHost Function()? explorer_terminal_host_factory,
  ExplorerTerminalHost Function()? scan_terminal_host_factory,
  Future<bool> Function(String)? confirm_host_action,
  Future<int> Function()? start_host,
  HostAccessSetup? access_setup,
}) {
  final composition =
      sdk_composition ?? ProductSdkComposition.for_current_host();
  final presentation = output ?? stdout;
  final diagnostics = error_output ?? stderr;

  late final RudraCli cli;
  // Keep construction and every reference to development factories behind a
  // compile-time guard so production AOT can discard their execution graph.
  final tasks = cli_build_profile == CliBuildProfile.development
      ? DevTasks(
          Directory.current.absolute,
          command_contributions: () => cli.command_contributions,
          output: presentation,
          error_output: diagnostics,
          macos_signing_identity:
              Platform.environment['RUDRA_MACOS_SIGNING_IDENTITY'],
        )
      : null;

  Future<bool> confirm(String question) async {
    if (confirm_host_action case final prompt?) return prompt(question);
    presentation.write('$question [y/N] ');
    return switch (stdin.readLineSync()?.trim().toLowerCase()) {
      'y' || 'yes' => true,
      _ => false,
    };
  }

  bool has_interactive_console() =>
      stdin.hasTerminal && presentation is Stdout && presentation.hasTerminal;

  final access =
      access_setup ??
      (Platform.isMacOS && composition.connection_params.transport == null
          ? HostAccessSetup(
              resolve_home: macos_host_access_home,
              is_interactive: has_interactive_console,
              confirm: confirm,
              open_settings: open_macos_host_access_settings,
              installed_app: MacOsResourceLayout.bundle_directory,
              output: presentation,
            )
          : null);

  Future<int> start_managed() async {
    if (start_host case final delegate?) {
      final status = await delegate();
      if (status == RudraExitCode.success.value) await access?.offer();
      return status;
    }
    try {
      final host = await compose_local_host_service(
        prepare_bundle: cli_build_profile == CliBuildProfile.development
            ? tasks!.prepare_host_bundle
            : null,
      );
      if (!await host.start(confirm: confirm, report: presentation.writeln)) {
        return RudraExitCode.host_unavailable.value;
      }
      // Provisioning, when needed, has now installed the real grant target.
      await access?.offer();
      return RudraExitCode.success.value;
    } catch (error) {
      return _host_failure(error, diagnostics);
    }
  }

  Future<int> stop_managed() async {
    try {
      final host = await compose_local_host_service();
      await host.stop();
      presentation.writeln('Rudra Host is stopped.');
      return RudraExitCode.success.value;
    } catch (error) {
      return _host_failure(error, diagnostics);
    }
  }

  Future<int> set_login_enabled(bool enabled) async {
    try {
      final host = await compose_local_host_service();
      await host.set_login_enabled(
        enabled: enabled,
        report: presentation.writeln,
      );
      return RudraExitCode.success.value;
    } catch (error) {
      return _host_failure(error, diagnostics);
    }
  }

  cli =
      RudraCli(
          profile: cli_build_profile,
          output: presentation,
          error_output: diagnostics,
          run_default: compose_welcome(
            sdk_composition: composition,
            output: presentation,
            error_output: diagnostics,
          ).show,
          invoke: (dispatch) async {
            try {
              return await dispatch();
            } on CliHostUnavailableException catch (error) {
              diagnostics.writeln('Rudra Host unavailable: ${error.cause}');
              return RudraExitCode.host_unavailable.value;
            } finally {
              await composition.sdk.close();
            }
          },
        )
        ..register_module(AboutCliModule.product(output: presentation))
        ..register_module(
          HostCliModule(
            run_host: ({required on_ready}) async {
              // This wrapper belongs only to the public foreground command.
              await access?.offer();
              await run_local_host(on_ready: on_ready);
            },
            start_managed: start_managed,
            stop_managed: stop_managed,
            set_login_enabled: set_login_enabled,
            compose_installation: compose_local_host_installation,
            confirm_removal: confirm,
            configure_access: access?.show,
            on_installed: access == null
                ? null
                : () {
                    if (has_interactive_console()) {
                      presentation.writeln(
                        'For broader scans, run rudra host access as the intended host user.',
                      );
                    }
                  },
            output: presentation,
            error_output: diagnostics,
          ),
        )
        ..register_module(
          ScanCliModule(
            connect: composition.connect,
            output: presentation,
            error_output: diagnostics,
            before_scan: access == null
                ? null
                : (root) => access.offer(scan_root: root),
            access_denied_hint: access == null
                ? null
                : HostAccessSetup.access_hint,
            create_terminal:
                scan_terminal_host_factory ??
                () => presentation is Stdout && presentation.hasTerminal
                    ? DartExplorerTerminalHost()
                    : null,
          ),
        )
        ..register_module(
          FilesystemCliModule.product(
            sdk_composition: composition,
            output: presentation,
            error_output: diagnostics,
          ),
        )
        ..register_module(
          WorkflowCliModule.product(
            sdk_composition: composition,
            output: presentation,
            error_output: diagnostics,
          ),
        )
        ..register_module(
          compose_explorer_cli(
            sdk_composition: composition,
            action_registry: ExplorerActionRegistry([
              WorkflowExplorerContribution(composition.sdk.workflows),
            ]),
            error_output: diagnostics,
            create_terminal_host: explorer_terminal_host_factory,
            access_denied_hint: access == null
                ? null
                : HostAccessSetup.access_hint,
            on_local_host_absent: () async {
              if (!await confirm(
                'The local Rudra host is unavailable. Start it now?',
              )) {
                return RudraExitCode.host_unavailable.value;
              }
              return start_managed();
            },
          ),
        );

  if (cli_build_profile == CliBuildProfile.development) {
    cli
      ..register_module(DevToolsCliModule(tasks!))
      ..register_module(AcceptanceCliModule(tasks, presentation))
      ..register_module(PlaygroundCliModule(presentation));
  }

  return cli;
}

int _host_failure(Object error, StringSink diagnostics) {
  diagnostics.writeln('Rudra Host operation failed. $error');
  return switch (error) {
    HostInstallationBusyException() => RudraExitCode.host_conflict.value,
    UnsupportedError() ||
    FileSystemException() => RudraExitCode.configuration_error.value,
    _ => RudraExitCode.software_error.value,
  };
}
