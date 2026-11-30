import 'package:rudra_platform_macos/rudra_platform_macos.dart';

import 'configuration/macos_launch_agent_configuration_conflict.dart';
import 'configuration/macos_launch_agent_configuration_inspector.dart';
import 'configuration/macos_launch_agent_configuration_observation.dart';
import 'configuration/macos_launch_agent_configuration_writer.dart';
import 'configuration/macos_launch_agent_directory_validation.dart';
import 'macos_launch_agent_configuration.dart';

export 'configuration/macos_launch_agent_configuration_conflict.dart';
export 'configuration/macos_launch_agent_configuration_observation.dart'
    show MacOsLaunchAgentConfigurationObservation;

/// Manages the native Rudra LaunchAgent configuration file.
///
/// Composes native directory validation, configuration inspection
/// and explicit filesystem mutation into configuration operations.
///
/// Configuration inspection and mutation require execution under
/// the managed non-root operating-system identity.
///
/// Existing incompatible resources are never deliberately replaced.
/// Uninstallation removes only recognized Rudra configuration and
/// preserves its containing directories and unrelated resources.
///
/// This capability does not inspect or modify native service
/// registration, activation policy or process execution.
///
/// The caller must serialize cooperating configuration mutations
/// and establish appropriate native service lifecycle prerequisites.
///
/// Path-based validation does not protect against deliberate
/// concurrent filesystem manipulation by the managed user.
///
/// Example:
/// ```dart
/// final store = MacOsLaunchAgentConfigurationStore(
///   user: user,
/// );
///
/// await store.install();
///
/// final observation = await store.inspect();
/// print(observation.configuration?.start_on_login);
/// ```
final class MacOsLaunchAgentConfigurationStore {
  /// Creates an inactive configuration store for [user].
  ///
  /// [home_directory] optionally substitutes native home resolution.
  /// [effective_uid] optionally substitutes effective identity resolution.
  ///
  /// All collaborators share the same managed identity and
  /// native filesystem validation policy.
  ///
  /// Alternative capabilities support trusted isolated testing.
  ///
  /// Throws [ArgumentError] for an invalid managed identity.
  factory MacOsLaunchAgentConfigurationStore({
    required DarwinUserIdentity user,
    DarwinHomeDirectory? home_directory,
    int Function()? effective_uid,
  }) {
    final validation = MacOsLaunchAgentDirectoryValidation(
      user: user,
      home_directory: home_directory,
      effective_uid: effective_uid,
    );

    final inspector = MacOsLaunchAgentConfigurationInspector(
      directory_validation: validation,
    );

    final writer = MacOsLaunchAgentConfigurationWriter(inspector: inspector);

    return MacOsLaunchAgentConfigurationStore._(
      inspector: inspector,
      writer: writer,
    );
  }

  /// Retains the composed [inspector] and [writer] capabilities.
  const MacOsLaunchAgentConfigurationStore._({
    required MacOsLaunchAgentConfigurationInspector inspector,
    required MacOsLaunchAgentConfigurationWriter writer,
  }) : _inspector = inspector,
       _writer = writer;

  /// Read-only managed configuration observation capability.
  final MacOsLaunchAgentConfigurationInspector _inspector;

  /// Explicit managed configuration mutation capability.
  final MacOsLaunchAgentConfigurationWriter _writer;

  /// Inspects the current managed configuration without mutation.
  ///
  /// Returns its resolved pathname and recognized configuration.
  /// A null configuration indicates confirmed absence.
  ///
  /// Incompatible resources, identity failures and native inspection
  /// failures propagate.
  Future<MacOsLaunchAgentConfigurationObservation> inspect() async {
    final observation = await _inspector.inspect();

    return (path: observation.path, configuration: observation.configuration);
  }

  /// Establishes the default managed service configuration.
  ///
  /// Existing recognized configuration remains unchanged, including
  /// an explicitly enabled automatic login startup policy.
  ///
  /// Creates the LaunchAgents directory when absent.
  /// Does not create or modify the user's home or Library directory.
  ///
  /// Incompatible resources and unsuccessful publication propagate.
  Future<void> install() async {
    var before = await _inspector.inspect();

    if (before.configuration != null) {
      return;
    }

    if (before.directory == null) {
      before = await _writer.create_directory(before);
    }

    await _writer.publish(
      before: before,
      configuration: const MacOsLaunchAgentConfiguration(),
    );
  }

  /// Updates the recognized automatic login startup configuration.
  ///
  /// [enabled] determines the new configured startup policy.
  ///
  /// Requires existing recognized configuration.
  /// An already satisfied policy requires no filesystem modification.
  ///
  /// The caller must establish that changing the native configuration
  /// is safe before invoking this operation.
  ///
  /// Incompatible resources and unsuccessful replacement propagate.
  Future<void> set_start_on_login(bool enabled) async {
    final before = await _inspector.inspect();

    final configuration = before.configuration;

    if (configuration == null) {
      throw MacOsLaunchAgentConfigurationConflict(
        'Managed configuration is not installed.',
        before.path,
      );
    }

    if (configuration.start_on_login == enabled) {
      return;
    }

    await _writer.publish(
      before: before,
      configuration: MacOsLaunchAgentConfiguration(start_on_login: enabled),
    );
  }

  /// Removes the recognized managed configuration file.
  ///
  /// Requires the caller to establish appropriate native lifecycle
  /// prerequisites before removal.
  ///
  /// An absent configuration requires no filesystem modification.
  /// Containing directories and unrelated entries remain unchanged.
  ///
  /// Incompatible resources and unsuccessful removal propagate.
  Future<void> uninstall() async {
    final before = await _inspector.inspect();

    if (before.configuration == null) {
      return;
    }

    await _writer.remove(before);
  }
}
