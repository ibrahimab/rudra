import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';

import 'macos_launchctl_failure.dart';

/// Executes explicit native service mutations.
///
/// Preserves original successful results as operation evidence.
/// Unsuccessful results propagate through MacOsLaunchctlFailure.
///
/// The consuming lifecycle step owns prerequisite validation.
///
/// No operation is implicitly retried or rolled back.
///
/// Example:
/// ```dart
/// final commands = MacOsServiceCommands(
///   launchctl: launchctl,
/// );
///
/// // The caller has established the required native prerequisites
/// // and retains service operation ownership.
/// final result = await commands.bootstrap(configuration_path);
///
/// print(result.exitCode);
/// ```
final class MacOsServiceCommands {
  /// Creates inactive commands using [launchctl].
  const MacOsServiceCommands({required DarwinLaunchctl launchctl})
    : _launchctl = launchctl;

  /// Native user-scoped command capability.
  final DarwinLaunchctl _launchctl;

  /// Registers the validated configuration at [path].
  ///
  /// Registration may activate execution through RunAtLoad.
  Future<ProcessResult> bootstrap(String path) =>
      _execute('bootstrap', _launchctl.bootstrap(path));

  /// Requests execution without replacing an existing process.
  Future<ProcessResult> kickstart() =>
      _execute('kickstart', _launchctl.kickstart());

  /// Requests graceful SIGTERM delivery through launchd.
  Future<ProcessResult> terminate() =>
      _execute('kill SIGTERM', _launchctl.terminate());

  /// Retires a previously validated inactive registration.
  Future<ProcessResult> bootout() => _execute('bootout', _launchctl.bootout());

  /// Establishes the requested activation policy.
  ///
  /// [enabled] determines whether activation is permitted.
  /// Does not register, start or terminate the service.
  Future<ProcessResult> set_enabled(bool enabled) => enabled
      ? _execute('enable', _launchctl.enable())
      : _execute('disable', _launchctl.disable());

  /// Requires successful completion of native [execution].
  ///
  /// [operation] identifies the native responsibility for diagnostics.
  ///
  /// Returns the original successful result.
  /// Unsuccessful native results and execution failures propagate.
  Future<ProcessResult> _execute(
    String operation,
    Future<ProcessResult> execution,
  ) async {
    final result = await execution;

    // A failed native mutation may already have changed service
    // resources. Preserve the result rather than translating it
    // into absence, inactivity or an invitation to retry.
    if (result.exitCode != 0) {
      throw MacOsLaunchctlFailure(operation: operation, result: result);
    }

    return result;
  }
}
