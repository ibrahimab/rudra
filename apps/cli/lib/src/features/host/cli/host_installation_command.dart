import 'package:args/command_runner.dart';
import 'package:rudra_host/rudra_host.dart';
import 'package:rudra_sdk/rudra_sdk.dart';

import '../../../core/cli/rudra_exit_code.dart';

/// Identifies an explicitly requested host installation command.
///
/// Planning inspects the requested installation. Installation runs the
/// explicitly selected provisioning operation.
enum HostInstallationCommandKind {
  /// Inspects intended installation changes without mutation.
  plan('Inspect the intended host installation changes.'),

  /// Establishes the requested host installation.
  install('Install the Rudra host for the intended user.'),

  /// Verifies installed host resources without mutation.
  verify('Verify the Rudra host installation.'),

  /// Removes the intended user's managed runtime resources.
  uninstall('Uninstall Rudra for one user or the whole machine.');

  /// Associates an operation with its help [description].
  const HostInstallationCommandKind(this.description);

  /// Description displayed by the CLI help system.
  final String description;
}

/// Translates explicit CLI requests into host installation operations.
///
/// The command presents portable installation plans and execution results.
/// Native composition and resource mutation remain application responsibilities.
///
/// This only constructs the command. Installing requires administrator
/// authorization and an explicit production app bundle.
///
/// Example:
/// ```dart
/// final output = StringBuffer();
/// final error_output = StringBuffer();
///
/// final command = HostInstallationCommand(
///   kind: HostInstallationCommandKind.install,
///   compose_installation: compose_local_host_installation,
///   output: output,
///   error_output: error_output,
/// );
/// ```
final class HostInstallationCommand extends Command<int> {
  /// Creates an inactive host installation command.
  ///
  /// [kind] selects the requested application operation.
  /// [compose_installation] supplies installation composition.
  /// [on_installed] optionally presents guidance after a successful install.
  /// [output] receives resource inspection and execution reports.
  /// [error_output] receives failure diagnostics.
  HostInstallationCommand({
    required HostInstallationCommandKind kind,
    required HostInstallationFactory compose_installation,
    Future<bool> Function(String)? confirm,
    void Function()? on_installed,
    required StringSink output,
    required StringSink error_output,
  }) : _kind = kind,
       _compose_installation = compose_installation,
       _confirm = confirm,
       _on_installed = on_installed,
       _output = output,
       _error_output = error_output {
    argParser.addMultiOption(
      'user',
      splitCommas: false,
      help: 'Explicit intended operating-system username.',
      valueHelp: 'username',
    );

    if (kind != HostInstallationCommandKind.uninstall) {
      argParser.addMultiOption(
        'bundle',
        splitCommas: false,
        help: 'Absolute path to an existing production executable bundle.',
        valueHelp: 'directory',
      );
    }

    if (kind == HostInstallationCommandKind.plan ||
        kind == HostInstallationCommandKind.uninstall) {
      argParser
        ..addFlag('all', negatable: false, help: 'Remove Rudra machine-wide.')
        ..addFlag(
          'purge',
          negatable: false,
          help: 'Also erase workflow history.',
        );
    }

    if (kind == HostInstallationCommandKind.plan) {
      argParser.addFlag(
        'uninstall',
        negatable: false,
        help: 'Inspect intended uninstallation changes instead.',
      );
    }
  }

  /// Requested installation command operation.
  final HostInstallationCommandKind _kind;

  /// Injected installation application composition.
  final HostInstallationFactory _compose_installation;

  final Future<bool> Function(String)? _confirm;

  /// Guidance associated with a successful explicit installation.
  final void Function()? _on_installed;

  /// Destination for resource inspection and execution reports.
  final StringSink _output;

  /// Destination for installation diagnostics.
  final StringSink _error_output;

  /// Command identifier within the host namespace.
  @override
  String get name => _kind.name;

  /// Description displayed by the shared CLI help system.
  @override
  String get description => _kind.description;

  /// Supported explicit installation invocation.
  @override
  String get invocation => switch (_kind) {
    HostInstallationCommandKind.uninstall =>
      'rudra host uninstall (--user <username> | --all [--purge])',
    HostInstallationCommandKind.plan =>
      'rudra host plan --user <username> [--bundle <directory>]\n'
          'rudra host plan --uninstall (--user <username> | --all [--purge])',
    _ => 'rudra host $name --user <username>',
  };

  /// Validates and executes the requested installation operation.
  ///
  /// Returns success for an executable plan, satisfied verification
  /// or successful mutation result.
  ///
  /// Blocked plans and unsatisfied verification return configuration
  /// errors. Failed mutation returns a software error.
  ///
  /// Native ownership conflicts return the temporary host conflict status.
  /// Invalid command arguments throw [UsageException] before composition.
  @override
  Future<int> run() async {
    final options = argResults!;

    if (options.rest.isNotEmpty) {
      throw UsageException(
        'Host $name does not accept positional arguments.',
        usage,
      );
    }

    final users = options['user'] as List<String>;
    if (users.length > 1) {
      throw UsageException('Supply --user only once.', usage);
    }
    final username = users.singleOrNull;
    final plan_uninstall =
        _kind == HostInstallationCommandKind.plan &&
        options['uninstall'] as bool;
    final removing =
        plan_uninstall || _kind == HostInstallationCommandKind.uninstall;
    final can_select_scope =
        removing || _kind == HostInstallationCommandKind.plan;
    final all = can_select_scope && options['all'] as bool;
    final purge = can_select_scope && options['purge'] as bool;

    if ((!removing && (all || purge)) ||
        (purge && !all) ||
        (all && username != null)) {
      throw UsageException(
        'Select --user or --all for removal. --purge requires --all.',
        usage,
      );
    }
    if (!all && (username == null || username.trim().isEmpty)) {
      throw UsageException('An explicit intended user is required.', usage);
    }

    final bundles = _kind == HostInstallationCommandKind.uninstall
        ? const <String>[]
        : options['bundle'] as List<String>;
    if (bundles.length > 1) {
      throw UsageException('Supply --bundle only once.', usage);
    }
    final bundle_directory = bundles.singleOrNull;
    if (removing && bundle_directory != null) {
      throw UsageException(
        'Uninstallation planning does not require a source bundle.',
        usage,
      );
    }
    if (bundle_directory != null &&
        (!bundle_directory.startsWith('/') ||
            bundle_directory.contains('\u0000'))) {
      throw UsageException(
        'The executable bundle path must be absolute.',
        usage,
      );
    }

    final scope = switch ((removing, all, purge)) {
      (false, _, _) => null,
      (true, _, true) => HostRemovalScope.purge,
      (true, true, false) => HostRemovalScope.machine,
      _ => HostRemovalScope.user,
    };

    try {
      if (purge &&
          !plan_uninstall &&
          await _confirm?.call(
                'Permanently delete all Rudra workflow history and application data?',
              ) !=
              true) {
        _output.writeln('Rudra purge declined.');
        return RudraExitCode.success.value;
      }

      final installation = await _compose_installation(
        username: username,
        removal_scope: scope,
        bundle_directory: bundle_directory,
      );

      switch (_kind) {
        case HostInstallationCommandKind.plan:
          final plan = await installation.plan(
            operation: plan_uninstall
                ? HostInstallOperation.uninstall
                : HostInstallOperation.install,
          );

          _present_plan(plan);

          return plan.can_execute
              ? RudraExitCode.success.value
              : RudraExitCode.configuration_error.value;

        case HostInstallationCommandKind.verify:
          final plan = await installation.verify();

          _present_plan(plan);

          return plan.is_satisfied
              ? RudraExitCode.success.value
              : RudraExitCode.configuration_error.value;

        case HostInstallationCommandKind.install:
          final result = await installation.install();
          final status = _present_result(result);
          if (result.is_successful) _on_installed?.call();
          return status;

        case HostInstallationCommandKind.uninstall:
          return _present_result(
            await installation.uninstall(confirm_purge: purge),
          );
      }
    } on HostInstallationBusyException catch (error) {
      _error_output.writeln('Host installation ownership conflict: $error');

      return RudraExitCode.host_conflict.value;
    } on UnsupportedError catch (error) {
      _error_output.writeln('Host installation unavailable: $error');

      return RudraExitCode.configuration_error.value;
    } catch (error) {
      _error_output.writeln('Host $name failed: $error');

      return RudraExitCode.software_error.value;
    }
  }

  /// Presents the read-only installation [plan].
  ///
  /// Includes the disposition and diagnostic description of every
  /// registered installation responsibility.
  void _present_plan(HostInstallPlan plan) {
    _output.writeln('Host ${plan.operation.name} inspection');

    for (final entry in plan.entries) {
      _output.writeln(
        '${entry.step_id}: '
        '${entry.inspection.disposition.name}',
      );

      _output.writeln('  ${entry.inspection.description}');
    }

    _output.writeln('Plan executable: ${plan.can_execute}');

    _output.writeln('Resources satisfied: ${plan.is_satisfied}');
  }

  /// Presents every outcome in the installation [result].
  ///
  /// Returns success only when every requested responsibility
  /// completed successfully.
  ///
  /// Blocked preflight returns a configuration error. Other
  /// unsuccessful outcomes return a software error.
  int _present_result(HostInstallResult result) {
    _output.writeln('Host ${result.operation.name} result');

    for (final entry in result.entries) {
      _output.writeln('${entry.step_id}: ${entry.status.name}');

      _output.writeln('  ${entry.description}');

      if (entry.error != null) {
        _error_output.writeln('${entry.step_id}: ${entry.error}');
      }
    }

    if (result.is_successful) {
      _output.writeln('Host ${result.operation.name} completed.');

      return RudraExitCode.success.value;
    }

    _error_output.writeln(
      'Host ${result.operation.name} did not complete successfully.',
    );

    final blocked = result.entries.any(
      (entry) => entry.status == HostInstallStepStatus.blocked,
    );

    return blocked
        ? RudraExitCode.configuration_error.value
        : RudraExitCode.software_error.value;
  }
}
