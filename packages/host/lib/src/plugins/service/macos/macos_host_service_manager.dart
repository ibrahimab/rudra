import 'dart:io';

import 'package:rudra_sdk/rudra_sdk.dart';

import '../lifecycle/service_operation_lifetime.dart';
import 'login/macos_login_integration.dart';

/// Coordinates Rudra installation, optional login startup and explicit runtime.
///
/// A startup request with missing resources can ask for provisioning. Once
/// approved provisioning completes, startup rechecks installation and waits for
/// authenticated readiness under coordination.
///
/// `manager` is the MacOsHostServiceManager configured by the macOS host
/// service plugin. Inspection reads the installer plan for that user.
///
/// Example:
/// ```dart
/// final plan = await manager.inspect_installation(); // returns: HostInstallPlan
/// final requires_provisioning = !plan.is_satisfied;
/// ```
final class MacOsHostServiceManager implements HostServiceManager {
  /// Configures the application lifecycle with inactive native capabilities.
  ///
  /// [operations], [machine] and [inactive_host] retain per-user service
  /// serialization, installer exclusion and exclusive execution respectively.
  /// [inspect_installation], [provision] and [is_coordinated] integrate
  /// installation planning and consent. [require_login_bundle] validates
  /// the installed app used for Service Management even if other resources
  /// need repair. [inspect_login], [register_login], [unregister_login] and
  /// [legacy_agent] supply native login operations. [is_owned],
  /// [wait_until_ready], [launch] and [shutdown] supply runtime operations.
  const MacOsHostServiceManager({
    required this.operations,
    required this.machine,
    required this.inactive_host,
    required this.inspect_installation,
    required this.provision,
    required this.require_login_bundle,
    required this.is_owned,
    required this.wait_until_ready,
    required this.inspect_login,
    required this.register_login,
    required this.unregister_login,
    required this.legacy_agent,
    required this.launch,
    required this.shutdown,
    required this.is_coordinated,
  });

  /// Serializes explicit lifecycle requests for one user.
  final ServiceOperationLifetime operations;

  /// Excludes installer mutations while startup or shutdown is in progress.
  final ServiceOperationLifetime machine;

  /// Reserves exclusive execution while unregistration can terminate an agent.
  final ServiceOperationLifetime inactive_host;

  /// Inspects the required resources, including the bundled app.
  final Future<HostInstallPlan> Function() inspect_installation;

  /// Provisions the missing resources after explicit consent.
  final Future<void> Function() provision;

  /// Validates the installed application used to confirm unregistration.
  final Future<void> Function() require_login_bundle;

  /// Observes the host execution lease.
  final Future<bool> Function() is_owned;

  /// Waits within a deadline for authenticated application readiness.
  final Future<bool> Function(Duration timeout) wait_until_ready;

  /// Reads the public Service Management status.
  final Future<MacOsLoginStatus> Function() inspect_login;

  /// Registers the bundled login agent after explicit consent.
  final Future<MacOsLoginStatus> Function() register_login;

  /// Unregisters the bundled agent and reads the resulting status.
  final Future<MacOsLoginStatus> Function() unregister_login;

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

  /// Starts or confirms an authenticated managed host on macOS.
  ///
  /// [confirm] supplies separate consent for provisioning and login startup.
  /// [report] receives status and login registration diagnostics.
  ///
  /// Returns false if required provisioning is declined. Returns true once
  /// authenticated readiness is confirmed. An unresponsive lease owner or
  /// failed readiness check raises [StateError]. Native failures can propagate.
  @override
  Future<bool> start({
    required Future<bool> Function(String) confirm,
    required void Function(String) report,
  }) async {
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

    return machine.run(
      () => operations.run(() async {
        await _require_installed();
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
      }),
    );
  }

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
    final bool may_launch;
    try {
      may_launch = await _enable_login(confirm: confirm, report: report);
    } catch (error) {
      report('Rudra login startup could not be configured. $error');
      return;
    }
    if (may_launch) {
      // Registration gives the agent a chance to claim ownership first.
      // The execution lease still arbitrates a late launch.
      await wait_until_ready(_registration_grace);
    }
  }

  /// Changes the bundled login registration under machine and service ownership.
  ///
  /// [enabled] selects registration or removal.
  /// [report] receives the confirmed native status or the approval prompt.
  ///
  /// Enabling requires a satisfied installation. Unregistering an active
  /// registration requires exclusive execution ownership. Native failures and
  /// conflicting ownership can prevent the requested change.
  @override
  Future<void> set_login_enabled({
    required bool enabled,
    required void Function(String message) report,
  }) => machine.run(
    () => operations.run(() async {
      if (enabled) {
        await _require_installed();
        await _enable_login(report: report);
      } else {
        await _disable_login(report);
      }
    }),
  );

  /// Applies the shared registration policy after installation validation.
  ///
  /// [confirm] is supplied only when startup offers optional registration.
  /// [report] receives the public status. Returns true when this request
  /// registered an eligible agent that might now start.
  Future<bool> _enable_login({
    Future<bool> Function(String prompt)? confirm,
    required void Function(String message) report,
  }) async {
    final legacy = await legacy_agent();
    if (legacy != null) {
      throw StateError(
        'Legacy Rudra login definition at $legacy requires explicit '
        'retirement before login startup can be configured.',
      );
    }

    var status = await inspect_login();
    final needs_registration = _is_unregistered(status);
    if (needs_registration) {
      if (confirm != null &&
          !await confirm('Start Rudra automatically when you log in?')) {
        return false;
      }
      status = await register_login();
    }
    switch (status) {
      case MacOsLoginStatus.enabled:
        report('macOS reports Rudra is eligible to start at login.');
        return needs_registration;
      case MacOsLoginStatus.requires_approval:
        report('Rudra login startup requires approval in System Settings.');
        return false;
      case MacOsLoginStatus.not_registered:
      case MacOsLoginStatus.not_found:
        throw StateError('macOS did not confirm Rudra login registration.');
    }
  }

  /// Confirms absence of the bundled registration and reports it via [report].
  ///
  /// Holds the same per-user lock as a running host across unregistration.
  /// A point-in-time inactivity observation would allow a login launch to
  /// acquire ownership between the check and the native operation.
  Future<void> _disable_login(void Function(String) report) async {
    await require_login_bundle();
    if (!_is_unregistered(await inspect_login())) {
      final MacOsLoginStatus status;
      try {
        status = await inactive_host.run(unregister_login);
      } on HostAlreadyOwnedException {
        throw StateError(
          'Rudra Host is running. Stop it before disabling automatic login.',
        );
      }
      if (!_is_unregistered(status)) {
        throw StateError('macOS still reports a Rudra login registration.');
      }
    }
    report('macOS reports the bundled Rudra login agent is unregistered.');
  }

  /// Treats absence statuses as no registration after bundle validation.
  bool _is_unregistered(MacOsLoginStatus status) =>
      status == MacOsLoginStatus.not_registered ||
      status == MacOsLoginStatus.not_found;

  /// Requires compatible installed resources without offering provisioning.
  Future<void> _require_installed() async {
    final installed = await inspect_installation();
    _require_safe(installed);
    if (!installed.is_satisfied) {
      throw FileSystemException(
        'Required Rudra host installation resources are missing. '
        'Run host install or host start first.',
      );
    }
  }

  /// Requests graceful exit of the managed host while holding lifecycle
  /// coordination.
  ///
  /// Returns when no host lease remains. Missing installation coordination
  /// requires evidence that no host currently holds ownership. A failed
  /// shutdown or unconfirmed exit propagates to the caller.
  @override
  Future<void> stop() async {
    if (!await is_coordinated()) {
      if (await is_owned()) {
        throw StateError(
          'Host ownership exists without installation coordination.',
        );
      }
      return;
    }
    await machine.run(
      () => operations.run(() async {
        if (await is_owned()) await shutdown();
        if (await is_owned()) {
          throw StateError(
            'Rudra still retains host ownership after shutdown.',
          );
        }
      }),
    );
  }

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
