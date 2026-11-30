import 'dart:io';

import 'package:rudra_sdk/rudra_sdk.dart';

import '../macos_launch_agent_configuration_store.dart';

import 'macos_launchctl_failure.dart';
import 'macos_registration_evidence.dart';

/// Immutable observation of configuration and native service conditions.
///
/// Retains the original native results required for diagnostic
/// reporting and subsequent lifecycle decisions.
///
/// Observations are collected independently and do not represent
/// an atomic operating-system snapshot.
///
/// Example:
/// ```dart
/// final observation = await observer.observe();
///
/// if (observation.require_registration()) {
///   print(observation.require_running());
/// }
///
/// final status = observation.status;
/// print(status.installation);
/// ```
final class MacOsServiceObservation {
  /// Creates an observation from independently established evidence.
  ///
  /// [configuration] describes recognized configuration or absence.
  /// [configuration_conflict] retains an incompatible resource failure.
  /// [registration] describes native registration and execution.
  /// [is_enabled] describes native activation policy.
  /// [domain_result], [service_result] and [policy_result] retain
  /// the original launchctl observations.
  const MacOsServiceObservation({
    required this.configuration,
    required this.configuration_conflict,
    required this.registration,
    required this.is_enabled,
    required this.domain_result,
    required this.service_result,
    required this.policy_result,
  });

  /// Recognized configuration observation, when available.
  final MacOsLaunchAgentConfigurationObservation? configuration;

  /// Incompatible configuration failure, when encountered.
  final MacOsLaunchAgentConfigurationConflict? configuration_conflict;

  /// Native registration and process execution evidence.
  final MacOsRegistrationEvidence registration;

  /// Observed native activation policy.
  final bool? is_enabled;

  /// Original graphical domain inspection result.
  final ProcessResult domain_result;

  /// Original service inspection result, when attempted.
  final ProcessResult? service_result;

  /// Original activation policy inspection result, when attempted.
  final ProcessResult? policy_result;

  /// Returns the portable public service observation.
  ///
  /// Native registration under the expected label is not reported
  /// as a confirmed managed registration unless its observed
  /// definition matches the recognized configuration.
  HostServiceStatus get status {
    final installation = _resolve_installation();

    final has_managed_registration_evidence =
        _has_managed_registration_evidence();

    return HostServiceStatus(
      installation: installation,
      is_enabled: is_enabled,
      is_registered: has_managed_registration_evidence
          ? registration.registered
          : null,
      is_running: has_managed_registration_evidence
          ? registration.running
          : null,
      start_on_login: configuration?.configuration?.start_on_login,
    );
  }

  /// Resolves the portable installation condition from configuration
  /// observations.
  ///
  /// Incompatible resources take precedence over other configuration
  /// evidence.
  ///
  /// Missing observations remain unknown. A successful observation
  /// without a managed definition establishes confirmed absence.
  ///
  /// A recognized managed definition establishes installation.
  HostServiceInstallation _resolve_installation() {
    if (configuration_conflict != null) {
      return HostServiceInstallation.incompatible;
    }

    final observed = configuration;

    if (observed == null) {
      return HostServiceInstallation.unknown;
    }

    if (observed.configuration == null) {
      return HostServiceInstallation.absent;
    }

    return HostServiceInstallation.installed;
  }

  /// Determines whether native registration and execution observations
  /// may be exposed as managed service conditions.
  ///
  /// Confirmed registration absence establishes that no managed
  /// registration exists.
  ///
  /// An existing registration must match the recognized managed
  /// configuration before its process evidence can be exposed.
  ///
  /// Unknown or incompatible registrations remain unknown in the
  /// portable service observation.
  bool _has_managed_registration_evidence() {
    return registration.registered == false ||
        registration.matches_configuration == true;
  }

  /// Requires a trustworthy configuration observation.
  ///
  /// Returns recognized configuration or confirmed configuration
  /// absence.
  ///
  /// Incompatible configuration failures propagate.
  MacOsLaunchAgentConfigurationObservation require_configuration() {
    final conflict = configuration_conflict;

    if (conflict != null) {
      throw conflict;
    }

    final observed = configuration;

    if (observed == null) {
      throw StateError('Managed service configuration is unknown.');
    }

    return observed;
  }

  /// Requires recognized installed configuration.
  ///
  /// Returns the installed configuration observation.
  ///
  /// Throws when configuration is absent or incompatible.
  MacOsLaunchAgentConfigurationObservation require_installed() {
    final observed = require_configuration();

    if (observed.configuration == null) {
      throw StateError('Managed service configuration is not installed.');
    }

    return observed;
  }

  /// Requires an established, safe native registration condition.
  ///
  /// Returns false for confirmed absence and true for a recognized
  /// managed registration.
  ///
  /// Unknown observations and incompatible registrations fail.
  bool require_registration() {
    final registered = registration.registered;

    if (registered == null) {
      // Preserve original native failure diagnostics before reporting
      // an unknown condition from otherwise successful observations.
      _require_success('print domain', domain_result);
      _require_success('print service', service_result);

      throw StateError('Native service registration is unknown.');
    }

    if (registered) {
      _require_compatible_registration();
    }

    return registered;
  }

  /// Requires a registered native definition to match the recognized
  /// managed configuration.
  ///
  /// Explicit incompatibility differs from insufficient diagnostic
  /// evidence, although neither condition authorizes native mutation.
  ///
  /// Throws [StateError] when the loaded definition is incompatible
  /// or its compatibility cannot be established.
  void _require_compatible_registration() {
    final matches = registration.matches_configuration;

    if (matches == false) {
      throw StateError(
        'Native service registration is incompatible with '
        'the managed Rudra configuration.',
      );
    }

    if (matches == null) {
      throw StateError(
        'Native diagnostic evidence is insufficient to recognize '
        'the managed Rudra registration.',
      );
    }
  }

  /// Requires a trustworthy managed process execution condition.
  ///
  /// Returns true for observed execution or false for confirmed
  /// inactivity.
  ///
  /// Unknown execution or incompatible registration fails.
  bool require_running() {
    // Confirmed registration absence establishes managed inactivity,
    // independently of any foreground Rudra host execution.
    if (!require_registration()) {
      return false;
    }

    final running = registration.running;

    if (running == null) {
      throw StateError('Managed process execution is unknown.');
    }

    return running;
  }

  /// Requires confirmed managed process inactivity.
  ///
  /// Does not request termination or unregister the service.
  void require_stopped() {
    if (require_running()) {
      throw StateError('Managed service must be stopped first.');
    }
  }

  /// Requires an established native activation policy.
  ///
  /// Returns the observed activation permission.
  ///
  /// Native failures and unknown policy observations propagate.
  bool require_enabled() {
    final enabled = is_enabled;

    if (enabled == null) {
      _require_success('print domain', domain_result);
      _require_success('print-disabled', policy_result);

      throw StateError('Native service activation policy is unknown.');
    }

    return enabled;
  }

  /// Propagates an unsuccessful native [result] for [operation].
  ///
  /// A null result indicates that the operation was not attempted.
  /// The consuming prerequisite remains responsible for reporting
  /// the corresponding unknown condition.
  void _require_success(String operation, ProcessResult? result) {
    if (result != null && result.exitCode != 0) {
      throw MacOsLaunchctlFailure(operation: operation, result: result);
    }
  }
}
