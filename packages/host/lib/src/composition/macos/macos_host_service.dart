import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_sdk/rudra_sdk.dart';

import '../../ownership/macos/macos_installation_ownership.dart';
import '../../plugins/service/macos/login/macos_login_integration.dart';
import '../../plugins/service/macos/macos_host_service_plugin.dart';
import 'macos_host_composition.dart';
import 'macos_host_installer.dart';

/// Composes explicit lifecycle operations for the current macOS account.
///
/// [prepare_bundle] optionally builds or supplies a production bundle after
/// the user consents to provisioning. Release builds use their own app bundle.
///
/// Run in the intended account’s macOS login context after verifying the
/// installed app and its resources.
///
/// ```dart
/// import 'package:rudra_host/src/composition/macos/macos_host_service.dart';
///
/// Future<void> main() async {
///   final service = await compose_macos_host_service(); // returns: HostServiceManager
///   await service.set_login_enabled(enabled: true, report: print);
/// }
/// ```
Future<HostServiceManager> compose_macos_host_service({
  Future<String?> Function()? prepare_bundle,
}) async {
  if (macos_effective_uid() == 0) {
    throw UnsupportedError(
      'Host lifecycle commands require a non-root macOS user.',
    );
  }
  final identity = await Process.run('/usr/bin/id', ['-un']);
  if (identity.exitCode != 0) {
    throw StateError('Unable to resolve the current macOS account.');
  }
  final user = await DarwinDirectoryServices().resolve_user(
    identity.stdout.toString().trim(),
  );
  if (user.uid != macos_effective_uid()) {
    throw StateError('The current macOS account identity changed.');
  }

  final installation = await compose_macos_host_installation(
    username: user.name,
    allow_missing_bundle_source: true,
  );

  final registry = HostPlatformRegistry([
    MacOsHostServicePlugin(
      user: user,
      inspect_installation: installation.plan,
      provision: () async {
        const installed = MacOsResourceLayout.bundle_directory;
        // A release executable can supply its own signed app. The development
        // launcher supplies a build only when the installed app is missing.
        final executable = Platform.resolvedExecutable;
        const suffix = '/${MacOsResourceLayout.executable_relative_path}';
        final source = await Directory(installed).exists()
            ? installed
            : executable.endsWith(suffix)
            ? executable.substring(0, executable.length - suffix.length)
            : await prepare_bundle?.call();
        if (source == null) {
          throw StateError(
            'Run host start from the Rudra application bundle to provision it.',
          );
        }
        await require_macos_app_signature(source);
        final installer =
            '$source/${MacOsResourceLayout.executable_relative_path}';
        final process = await Process.start('/usr/bin/sudo', [
          '--',
          installer,
          'host',
          'install',
          '--user',
          user.name,
          if (source != installed) ...['--bundle', source],
        ], mode: ProcessStartMode.inheritStdio);
        if (await process.exitCode != 0) {
          throw StateError('Rudra host provisioning failed.');
        }
      },
    ),
  ]);
  return registry.require<HostServiceManager>();
}

/// Dispatches the private entrypoints used by the installed app.
///
/// Returns null for a public CLI invocation. The managed entrypoint executes
/// the same host runtime as foreground execution with graceful IPC shutdown
/// enabled. Service Management is invoked from the containing app.
Future<int?> run_macos_host_entrypoint(List<String> arguments) async {
  try {
    switch (arguments) {
      case ['_host-run']:
        await run_macos_host(managed: true, on_ready: (_, _) {});
        return 0;
      case ['_host-login', final operation]:
        if (Platform.resolvedExecutable !=
            MacOsResourceLayout.executable_path) {
          throw StateError(
            'Service Management requires the installed Rudra application.',
          );
        }
        final request = MacOsLoginOperation.values.byName(operation);
        final lease = request == MacOsLoginOperation.register
            ? await const MacOsInstallationOwnership().acquire_host()
            : null;
        try {
          final status = run_macos_login_operation(request);
          stdout.writeln(status.name);
          return 0;
        } finally {
          await lease?.release();
        }
    }
  } on HostAlreadyOwnedException {
    return 75;
  } catch (error) {
    stderr.writeln('Rudra host operation failed. $error');
    return 70;
  }
  return null;
}
