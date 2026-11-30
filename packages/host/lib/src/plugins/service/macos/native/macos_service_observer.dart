import 'package:rudra_platform_macos/rudra_platform_macos.dart';

import '../macos_launch_agent_configuration_store.dart';

import 'macos_launchctl_interpreter.dart';
import 'macos_service_observation.dart';

/// Collects independent native service observations.
///
/// Configuration inspection remains owned by the configuration store.
/// Native interpretation remains owned by MacOsLaunchctlInterpreter.
///
/// Construction performs no native operations.
///
/// Example:
/// ```dart
/// final observer = MacOsServiceObserver(
///   configuration: store,
///   launchctl: launchctl,
/// );
///
/// final observation = await observer.observe();
/// print(observation.status.is_running);
/// ```
final class MacOsServiceObserver {
  /// Creates an inactive native observer.
  ///
  /// [configuration] supplies managed configuration observations.
  /// [launchctl] supplies native graphical-domain observations.
  const MacOsServiceObserver({
    required MacOsLaunchAgentConfigurationStore configuration,
    required DarwinLaunchctl launchctl,
  }) : _configuration = configuration,
       _launchctl = launchctl;

  /// Managed configuration observation capability.
  final MacOsLaunchAgentConfigurationStore _configuration;

  /// Native launchctl observation capability.
  final DarwinLaunchctl _launchctl;

  /// Collects current managed service observations without mutation.
  ///
  /// Incompatible configuration is retained as explicit evidence.
  /// Other configuration inspection and process execution failures
  /// propagate.
  ///
  /// An unavailable graphical domain produces unknown registration,
  /// process execution and activation policy observations.
  Future<MacOsServiceObservation> observe() async {
    MacOsLaunchAgentConfigurationObservation? configuration;
    MacOsLaunchAgentConfigurationConflict? conflict;

    try {
      configuration = await _configuration.inspect();
    } on MacOsLaunchAgentConfigurationConflict catch (error) {
      // Configuration incompatibility is itself an observable condition.
      // Retain it without suppressing independent native service evidence.
      conflict = error;
    }

    // Service absence can be interpreted only in a recognizable
    // graphical login domain. Domain failure must not be treated
    // as evidence of an unregistered or stopped service.
    final domain = await _launchctl.inspect_domain();

    if (!MacOsLaunchctlInterpreter.confirms_domain(domain, _launchctl.uid)) {
      return MacOsServiceObservation(
        configuration: configuration,
        configuration_conflict: conflict,
        registration: MacOsLaunchctlInterpreter.unknown_registration,
        is_enabled: null,
        domain_result: domain,
        service_result: null,
        policy_result: null,
      );
    }

    // Registration and activation policy are independent native
    // responsibilities and require separate observations.
    final service = await _launchctl.inspect_service();
    final policy = await _launchctl.inspect_disabled();

    return MacOsServiceObservation(
      configuration: configuration,
      configuration_conflict: conflict,
      registration: MacOsLaunchctlInterpreter.registration(
        result: service,
        uid: _launchctl.uid,
        configuration: configuration,
      ),
      is_enabled: MacOsLaunchctlInterpreter.activation_policy(
        policy,
        // The recognized canonical configuration has no Disabled
        // key. An absent override therefore permits activation.
        default_enabled: configuration?.configuration == null ? null : true,
      ),
      domain_result: domain,
      service_result: service,
      policy_result: policy,
    );
  }
}
