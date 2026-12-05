import 'dart:ffi';
import 'dart:io';

import 'package:objective_c/objective_c.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';

import 'service_management.g.dart';

/// Public registration and authorization observations from Service Management.
///
/// Example
///
/// requires_approval means Service Management reports a registration that needs user approval. Authenticated host readiness is checked independently.
enum MacOsLoginStatus {
  /// Service Management reports no registration.
  not_registered,

  /// The registered agent is eligible to run at login.
  enabled,

  /// The registered agent requires approval in System Settings.
  requires_approval,

  /// Service Management could not find the service.
  not_found,
}

/// Explicit operations on Rudra's bundled, per-user login agent.
///
/// Example
///
/// Use status to inspect the bundled agent before offering login configuration.
/// Register or unregister only for the selected user operation.
enum MacOsLoginOperation {
  /// Inspect registration and authorization.
  status,

  /// Offer the bundled agent to Service Management after user consent.
  register,

  /// Retire the bundled agent after the host has stopped.
  unregister,
}

/// Calls Service Management from the signed application's own executable.
///
/// Service Management resolves the agent through the running process's app
/// bundle. The CLI running from Dart or from a relocated release invokes the
/// installed executable for [operation]. The calling application retains
/// the inactivity reservation throughout unregistration.
MacOsLoginStatus run_macos_login_operation(MacOsLoginOperation operation) {
  if (!Platform.isMacOS || macos_effective_uid() == 0) {
    throw UnsupportedError('Login integration requires a non-root macOS user.');
  }

  DynamicLibrary.open(
    '/System/Library/Frameworks/ServiceManagement.framework/ServiceManagement',
  );

  return autoReleasePool(() {
    final service = SMAppService.agentServiceWithPlistName(
      MacOsResourceLayout.login_agent_name.toNSString(),
    );
    switch (operation) {
      case MacOsLoginOperation.status:
        break;
      case MacOsLoginOperation.register:
        _register_if_needed(service);
      case MacOsLoginOperation.unregister:
        // A signed, validated bundle has no agent for this invocation when
        // Service Management reports either absence status. A fresh bundle
        // returns notFound and rejects an unconditional unregister call.
        if (_is_registered(service.status) &&
            !service.unregisterAndReturnError()) {
          throw StateError('macOS did not confirm login unregistration.');
        }
    }

    final status = switch (service.status) {
      SMAppServiceStatus.SMAppServiceStatusNotRegistered =>
        MacOsLoginStatus.not_registered,
      SMAppServiceStatus.SMAppServiceStatusEnabled => MacOsLoginStatus.enabled,
      SMAppServiceStatus.SMAppServiceStatusRequiresApproval =>
        MacOsLoginStatus.requires_approval,
      SMAppServiceStatus.SMAppServiceStatusNotFound =>
        MacOsLoginStatus.not_found,
    };

    if (operation == MacOsLoginOperation.unregister &&
        status != MacOsLoginStatus.not_registered &&
        status != MacOsLoginStatus.not_found) {
      throw StateError('macOS still reports a login registration.');
    }
    if (operation == MacOsLoginOperation.register &&
        status != MacOsLoginStatus.enabled &&
        status != MacOsLoginStatus.requires_approval) {
      throw StateError('macOS did not confirm login registration.');
    }

    return status;
  });
}

/// Registers [service] only when macOS reports no existing registration.
///
/// Settings may change after the caller reads status or asks for consent.
/// A fresh status also distinguishes confirmed System Settings approval
/// requirements from errors that left the registration absent.
void _register_if_needed(SMAppService service) {
  if (_is_registered(service.status)) return;
  try {
    service.registerAndReturnError();
  } on NSErrorException catch (error) {
    if (!_is_registered(service.status)) {
      throw StateError(
        'macOS declined login registration. Check Rudra in System Settings. '
        '$error',
      );
    }
  }
}

/// Returns whether [status] describes a registered agent.
bool _is_registered(SMAppServiceStatus status) =>
    status == SMAppServiceStatus.SMAppServiceStatusEnabled ||
    status == SMAppServiceStatus.SMAppServiceStatusRequiresApproval;

/// Validates the complete installed application's code signature.
Future<void> require_macos_app_signature(String bundle) async {
  final verified = await Process.run('/usr/bin/codesign', [
    '--verify',
    '--strict',
    '--deep',
    bundle,
  ]);
  if (verified.exitCode != 0) {
    throw FileSystemException(
      'Rudra application signature verification failed.',
      bundle,
    );
  }
}

/// Invokes the installed application's Service Management operation.
///
/// [operation] selects the native action. The caller must retain exclusive
/// installation ownership or an inactive host's execution lease during
/// unregistration. An administrator uses [user]'s bootstrap and effective
/// identity for per-user uninstallation.
Future<MacOsLoginStatus> invoke_macos_login_operation(
  MacOsLoginOperation operation, {
  required DarwinUserIdentity user,
}) async {
  const executable = MacOsResourceLayout.executable_path;
  final arguments = ['_host-login', operation.name];

  final ProcessResult result;
  if (macos_effective_uid() == user.uid) {
    result = await Process.run(executable, arguments);
  } else if (macos_effective_uid() == 0) {
    result = await Process.run('/bin/launchctl', [
      'asuser',
      user.uid.toString(),
      '/usr/bin/sudo',
      '-n',
      '-u',
      '#${user.uid}',
      '--',
      executable,
      ...arguments,
    ]);
  } else {
    throw StateError('Login integration requires the intended macOS user.');
  }

  if (result.exitCode != 0) {
    throw StateError(
      'Login integration ${operation.name} failed. ${result.stderr.toString().trim()}',
    );
  }
  return MacOsLoginStatus.values.byName(result.stdout.toString().trim());
}

/// Requires an active graphical bootstrap before inspecting another user's agent.
///
/// Uses the domain query's exit status. Service state is obtained from
/// Service Management in the target bootstrap, with the user's credentials.
Future<MacOsLoginStatus> inspect_macos_login_for_removal(
  MacOsLoginOperation operation,
  DarwinUserIdentity user,
) async {
  final session = await Process.run('/bin/launchctl', [
    'print',
    'gui/${user.uid}',
  ]);
  if (session.exitCode != 0) {
    throw StateError(
      'Cannot confirm Rudra login registration for ${user.name} (UID ${user.uid}). '
      'Keep that user logged in to a macOS graphical session and retry.',
    );
  }
  return invoke_macos_login_operation(operation, user: user);
}

/// Locates a legacy definition without changing its files, label or policy.
///
/// launchd does not expose a supported way to bind a loaded legacy label to
/// this file. Even a canonical-looking file cannot authorize its removal.
Future<String?> find_legacy_launch_agent(DarwinUserIdentity user) async {
  final home = await DarwinHomeDirectory().resolve(user);
  final path =
      '$home/Library/LaunchAgents/${MacOsResourceLayout.legacy_agent_label}.plist';
  try {
    DarwinLStat().inspect(path);
    return path;
  } on FileSystemException catch (error) {
    if (error.osError?.errorCode == 2) return null;
    rethrow;
  }
}
