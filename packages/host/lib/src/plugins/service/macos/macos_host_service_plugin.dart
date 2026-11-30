import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_sdk/rudra_sdk.dart';

import '../../../install/steps/executable/macos/macos_executable_bundle_provisioner.dart';
import '../../../ownership/macos/macos_installation_ownership.dart';

import '../lifecycle/service_operation_lifetime.dart';

import 'configuration/macos_launch_agent_directory_validation.dart';

import 'native/macos_inactive_registration_retirement.dart';
import 'native/macos_service_commands.dart';
import 'native/macos_service_observer.dart';
import 'native/macos_service_verification.dart';

import 'ownership/macos_host_execution_probe.dart';
import 'ownership/macos_service_operation_ownership.dart';

import 'startup/macos_start_prerequisites.dart';

import 'macos_host_service_manager.dart';
import 'macos_launch_agent_configuration.dart';
import 'macos_launch_agent_configuration_store.dart';

/// Contributes native macOS service management to the platform registry.
///
/// Composes inactive service capabilities for one trusted non-root
/// operating-system identity.
///
/// Plugin registration does not perform native service inspection,
/// resource acquisition, installation or activation.
///
/// Example:
/// ```dart
/// final registry = HostPlatformRegistry([
///   MacOsHostServicePlugin(user: user),
/// ]);
///
/// final service = registry.require<HostServiceManager>();
/// final status = await service.inspect();
/// ```
final class MacOsHostServicePlugin implements HostPlatformPlugin {
  /// Composes the native service manager for trusted [user].
  ///
  /// The native identity must have been established by trusted
  /// composition before constructing this plugin.
  ///
  /// Construction performs no native operations or resource acquisition.
  factory MacOsHostServicePlugin({required DarwinUserIdentity user}) {
    // Configuration and service operation ownership must resolve
    // the same trusted native account's configured home directory.
    final home_directory = DarwinHomeDirectory();

    final configuration = MacOsLaunchAgentConfigurationStore(
      user: user,
      home_directory: home_directory,
    );

    // Observation and mutation share one native command capability
    // targeting the same graphical domain and canonical service label.
    final launchctl = DarwinLaunchctl(
      uid: user.uid,
      label: MacOsLaunchAgentConfiguration.label,
    );

    final observer = MacOsServiceObserver(
      configuration: configuration,
      launchctl: launchctl,
    );

    final commands = MacOsServiceCommands(launchctl: launchctl);

    // Startup, shutdown and registration retirement share bounded
    // read-only verification of the same native service.
    final verification = MacOsServiceVerification(observer: observer);

    final retirement = MacOsInactiveRegistrationRetirement(
      commands: commands,
      verification: verification,
    );

    // Managed activation consumes existing production installation
    // resources. Service management must not implicitly provision them.
    const bundle = MacOsExecutableBundleProvisioner();

    final host_probe = MacOsHostExecutionProbe(uid: user.uid);

    final startup = MacOsStartPrerequisites(
      require_executable: () async {
        if (!await bundle.is_satisfied(null)) {
          throw StateError(
            'The installed production executable bundle is unavailable.',
          );
        }
      },
      is_host_owned: host_probe.is_owned,
    );

    const machine = MacOsInstallationOwnership();

    // Service operation ownership is independent of exclusive host
    // execution ownership. The managed host must remain able to
    // acquire its own execution resource during native activation.
    final service = MacOsServiceOperationOwnership(
      validation: MacOsLaunchAgentDirectoryValidation(
        user: user,
        home_directory: home_directory,
      ),
    );

    // Machine-wide shared ownership is acquired first.
    // The managed host can acquire its own compatible shared lease
    // while service management retains its independent user lock.
    final lifetime = ServiceOperationLifetime([
      machine.acquire_host,
      service.acquire,
    ]);

    return MacOsHostServicePlugin._(
      MacOsHostServiceManager(
        configuration: configuration,
        observer: observer,
        commands: commands,
        verification: verification,
        startup: startup,
        retirement: retirement,
        lifetime: lifetime,
      ),
    );
  }

  /// Retains the composed inactive [manager].
  const MacOsHostServicePlugin._(this._manager);

  /// Inactive native service capability.
  final HostServiceManager _manager;

  /// Stable native service plugin identifier.
  @override
  String get id => 'service.macos.launchagent';

  /// Registers native service management through [registration].
  ///
  /// No native resource or operation is activated by registration.
  @override
  void register(HostPlatformRegistration registration) {
    registration.add<HostServiceManager>(_manager);
  }
}
