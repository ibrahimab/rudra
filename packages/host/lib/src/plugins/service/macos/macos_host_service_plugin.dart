import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_sdk/rudra_sdk.dart';

import '../../../install/steps/executable/macos/macos_executable_bundle_provisioner.dart';
import '../../../lifecycle/macos/macos_managed_host.dart';
import '../../../ownership/macos/macos_host_ownership_provider.dart';
import '../../../ownership/macos/macos_installation_ownership.dart';
import '../lifecycle/service_operation_lifetime.dart';
import 'configuration/macos_launch_agent_directory_validation.dart';
import 'login/macos_login_integration.dart';
import 'macos_host_service_manager.dart';
import 'ownership/macos_service_operation_ownership.dart';

/// Registers the explicit local host lifecycle for a trusted macOS user.
///
/// Register the plugin for the trusted user when assembling the macOS
/// capability registry. Resolve [HostServiceManager] to drive explicit lifecycle
/// commands.
///
/// Use the trusted Darwin `user` and the HostInstallation supplied by native
/// composition. The plugin registers the inactive service capability.
///
/// Example:
/// ```dart
/// final plugin = MacOsHostServicePlugin(
///   user: user,
///   inspect_installation: () => installation.plan(),
///   provision: () async {
///     await installation.install();
///   },
/// );
/// final registry = HostPlatformRegistry([plugin]);
/// final service = registry.require<HostServiceManager>();
/// ```
final class MacOsHostServicePlugin implements HostPlatformPlugin {
  /// Assembles inactive capabilities for [user].
  ///
  /// [inspect_installation] reads the current resource plan and [provision]
  /// delegates administrator-authorized provisioning to the installer.
  factory MacOsHostServicePlugin({
    required DarwinUserIdentity user,
    required Future<HostInstallPlan> Function() inspect_installation,
    required Future<void> Function() provision,
  }) {
    const machine = MacOsInstallationOwnership();
    final service = MacOsServiceOperationOwnership(
      validation: MacOsLaunchAgentDirectoryValidation(user: user),
    );
    final host = MacOsManagedHost(user.uid);
    const bundle = MacOsExecutableBundleProvisioner(
      verify_signature: require_macos_app_signature,
    );
    return MacOsHostServicePlugin._(
      MacOsHostServiceManager(
        operations: ServiceOperationLifetime([service.acquire]),
        machine: ServiceOperationLifetime([machine.acquire_host]),
        inactive_host: ServiceOperationLifetime([
          const MacOsHostOwnershipProvider().acquire,
        ]),
        inspect_installation: inspect_installation,
        provision: provision,
        require_login_bundle: () async {
          await bundle.is_satisfied(null);
        },
        is_owned: host.is_owned,
        wait_until_ready: host.wait_until_ready,
        inspect_login: () => invoke_macos_login_operation(
          MacOsLoginOperation.status,
          user: user,
        ),
        register_login: () => invoke_macos_login_operation(
          MacOsLoginOperation.register,
          user: user,
        ),
        unregister_login: () => invoke_macos_login_operation(
          MacOsLoginOperation.unregister,
          user: user,
        ),
        legacy_agent: () => find_legacy_launch_agent(user),
        launch: host.launch,
        shutdown: host.stop,
        is_coordinated: machine.is_provisioned,
      ),
    );
  }

  const MacOsHostServicePlugin._(this._manager);

  final HostServiceManager _manager;

  /// Stable identifier for the macOS host service contribution.
  @override
  String get id => 'service.macos.launchagent';

  /// Contributes the inactive host service manager to [registration]. Runtime
  /// acquisition is deferred until the manager is used.
  @override
  void register(HostPlatformRegistration registration) {
    registration.add<HostServiceManager>(_manager);
  }
}
