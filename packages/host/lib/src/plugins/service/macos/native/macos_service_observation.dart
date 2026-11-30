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
    final installation = configuration_conflict != null
        ? HostServiceInstallation.incompatible
        : configuration == null
        ? HostServiceInstallation.unknown
        : configuration!.configuration == null
        ? HostServiceInstallation.absent
        : HostServiceInstallation.installed;

    final recognized_registration =
        registration.registered == false ||
        registration.matches_configuration == true;

    return HostServiceStatus(
      installation: installation,
      is_enabled: is_enabled,
      is_registered: recognized_registration ? registration.registered : null,
      is_running: recognized_registration ? registration.running : null,
      start_on_login: configuration?.configuration?.start_on_login,
    );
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
      _require_success('print domain', domain_result);
      _require_success('print service', service_result);

      throw StateError('Native service registration is unknown.');
    }

    if (registered && registration.matches_configuration != true) {
      throw StateError(
        'Native service registration cannot be recognized '
        'as the managed Rudra service.',
      );
    }

    return registered;
  }

  /// Requires a trustworthy managed process execution condition.
  ///
  /// Returns true for observed execution or false for confirmed
  /// inactivity.
  ///
  /// Unknown execution or incompatible registration fails.
  bool require_running() {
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
