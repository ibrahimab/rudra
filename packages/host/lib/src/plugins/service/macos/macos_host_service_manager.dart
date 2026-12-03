import 'dart:io';

import 'package:rudra_sdk/rudra_sdk.dart';

import '../lifecycle/service_operation_lifetime.dart';
import 'login/macos_login_integration.dart';

/// Coordinates Rudra installation, optional login startup and explicit runtime.
final class MacOsHostServiceManager implements HostServiceManager {
  /// Configures the application lifecycle with inactive native capabilities.
  const MacOsHostServiceManager({
    required this.operations,
    required this.machine,
    required this.inspect_installation,
    required this.provision,
    required this.is_owned,
    required this.wait_until_ready,
    required this.inspect_login,
    required this.register_login,
    required this.legacy_agent,
    required this.launch,
    required this.shutdown,
    required this.is_coordinated,
  });

  /// Serializes explicit lifecycle requests for one user.
  final ServiceOperationLifetime operations;

  /// Excludes installer mutations while startup or shutdown is in progress.
  final ServiceOperationLifetime machine;

  /// Inspects the required resources, including the bundled app.
  final Future<HostInstallPlan> Function() inspect_installation;

  /// Provisions the missing resources after explicit consent.
  final Future<void> Function() provision;

  /// Observes the host execution lease.
  final Future<bool> Function() is_owned;

  /// Waits within a deadline for authenticated application readiness.
  final Future<bool> Function(Duration timeout) wait_until_ready;

  /// Reads the public Service Management status.
  final Future<MacOsLoginStatus> Function() inspect_login;

  /// Registers the bundled login agent after explicit consent.
  final Future<MacOsLoginStatus> Function() register_login;

  /// Finds a legacy definition that requires explicit retirement.
  final Future<String?> Function() legacy_agent;

  /// Starts an independent managed process.
  final Future<void> Function() launch;

  /// Requests and confirms graceful managed process exit.
  final Future<void> Function() shutdown;

  /// Checks whether native installer exclusion has been provisioned.
  final Future<bool> Function() is_coordinated;

  static const _startup_timeout = Duration(seconds: 8);
  static const _registration_grace = Duration(seconds: 2);

  @override
  Future<bool> start({
    required Future<bool> Function(String) confirm,
    required void Function(String) report,
  }) => operations.run(() async {
    if (await is_coordinated() && await machine.run(_existing_host)) {
      report('Rudra Host is ready.');
      return true;
    }

    final plan = await inspect_installation();
    _require_safe(plan);
    if (!plan.is_satisfied || !await is_coordinated()) {
      if (!await confirm(
        'Provision the missing Rudra host resources with administrator authorization?',
      )) {
        return false;
      }
      // Provisioning needs exclusive machine ownership. Acquire shared
      // ownership only after the installer has released its lease.
      await provision();
    }

    return machine.run(() async {
      final installed = await inspect_installation();
      _require_safe(installed);
      if (!installed.is_satisfied) {
        throw StateError(
          'Required Rudra host installation resources are missing.',
        );
      }
      if (!await _existing_host()) {
        await _offer_login(confirm, report);
        // Registration may have begun launching the agent. The execution
        // lease also excludes a foreground host racing this request.
        if (!await _existing_host()) {
          await launch();
          if (!await wait_until_ready(_startup_timeout)) {
            throw StateError(
              'Rudra Host did not reach authenticated readiness.',
            );
          }
        }
      }
      report('Rudra Host is ready.');
      return true;
    });
  });

  Future<bool> _existing_host() async {
    if (!await is_owned()) return false;
    if (!await wait_until_ready(_startup_timeout)) {
      throw StateError('A Rudra host retains ownership but is unresponsive.');
    }
    return true;
  }

  Future<void> _offer_login(
    Future<bool> Function(String) confirm,
    void Function(String) report,
  ) async {
    final MacOsLoginStatus status;
    try {
      final legacy = await legacy_agent();
      if (legacy != null) {
        report(
          'Legacy Rudra login definition at $legacy requires explicit '
          'retirement before login startup can be configured.',
        );
        return;
      }
      status = await inspect_login();
    } catch (error) {
      report('Rudra login authorization could not be inspected. $error');
      return;
    }
    switch (status) {
      case MacOsLoginStatus.enabled:
        report('macOS reports Rudra is eligible to start at login.');
      case MacOsLoginStatus.requires_approval:
        report('Rudra login startup requires approval in System Settings.');
      case MacOsLoginStatus.not_registered:
      case MacOsLoginStatus.not_found:
        if (!await confirm('Start Rudra automatically when you log in?'))
          return;
        final MacOsLoginStatus registered;
        try {
          registered = await register_login();
        } catch (error) {
          report('Rudra login startup could not be configured. $error');
          return;
        }
        if (registered == MacOsLoginStatus.enabled) {
          // Give the agent started by registration the first chance to
          // claim ownership. Manual startup remains possible after bootout.
          await wait_until_ready(_registration_grace);
        } else {
          report('macOS has not authorized Rudra login startup.');
        }
    }
  }

  @override
  Future<void> stop() => operations.run(() async {
    if (!await is_coordinated()) {
      if (await is_owned()) {
        throw StateError(
          'Host ownership exists without installation coordination.',
        );
      }
      return;
    }
    await machine.run(() async {
      if (await is_owned()) await shutdown();
      if (await is_owned()) {
        throw StateError('Rudra still retains host ownership after shutdown.');
      }
    });
  });

  void _require_safe(HostInstallPlan plan) {
    if (plan.can_execute) return;
    final blocked = plan.entries
        .where(
          (entry) =>
              entry.inspection.disposition == HostInstallDisposition.blocked,
        )
        .map((entry) => entry.inspection.description)
        .join('\n');
    throw FileSystemException(
      'Rudra host installation is incompatible.\n$blocked',
    );
  }
}
