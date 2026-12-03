import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_sdk/rudra_sdk.dart';

import '../../../lifecycle/macos/macos_managed_host.dart';
import '../../../ownership/macos/macos_installation_ownership.dart';
import '../lifecycle/service_operation_lifetime.dart';
import 'configuration/macos_launch_agent_directory_validation.dart';
import 'login/macos_login_integration.dart';
import 'macos_host_service_manager.dart';
import 'ownership/macos_service_operation_ownership.dart';

/// Registers the explicit local host lifecycle for a trusted macOS user.
final class MacOsHostServicePlugin implements HostPlatformPlugin {
  /// Assembles inactive capabilities for [user] and the host's installer.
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
    return MacOsHostServicePlugin._(
      MacOsHostServiceManager(
        operations: ServiceOperationLifetime([service.acquire]),
        machine: ServiceOperationLifetime([machine.acquire_host]),
        inspect_installation: inspect_installation,
        provision: provision,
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
        legacy_agent: () => find_legacy_launch_agent(user),
        launch: host.launch,
        shutdown: host.stop,
        is_coordinated: machine.is_provisioned,
      ),
    );
  }

  const MacOsHostServicePlugin._(this._manager);

  final HostServiceManager _manager;

  @override
  String get id => 'service.macos.launchagent';

  @override
  void register(HostPlatformRegistration registration) {
    registration.add<HostServiceManager>(_manager);
  }
}
