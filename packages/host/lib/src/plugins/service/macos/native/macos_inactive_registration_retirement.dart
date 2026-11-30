import 'dart:io';

import 'macos_service_commands.dart';
import 'macos_service_observation.dart';
import 'macos_service_verification.dart';

/// Evidence produced by inactive registration retirement.
///
/// [observed] describes the verified native registration condition.
/// [bootout_result] retains the successful native removal command
/// when one was necessary.
typedef MacOsRegistrationRetirementEvidence = ({
  MacOsServiceObservation observed,
  ProcessResult? bootout_result,
});

/// Retires a recognized inactive native service registration.
///
/// Active and unknown execution conditions prevent retirement.
///
/// This capability never attempts to satisfy inactivity through
/// implicit termination.
///
/// Configuration and activation policy remain unchanged.
///
/// Example:
/// ```dart
/// final retirement = MacOsInactiveRegistrationRetirement(
///   commands: commands,
///   verification: verification,
/// );
///
/// final observed = await observer.observe();
/// final evidence = await retirement.retire(observed);
///
/// assert(evidence.observed.registration.registered == false);
/// ```
final class MacOsInactiveRegistrationRetirement {
  /// Creates inactive registration retirement.
  ///
  /// [commands] supplies explicit native unregistration.
  /// [verification] confirms native registration absence.
  const MacOsInactiveRegistrationRetirement({
    required MacOsServiceCommands commands,
    required MacOsServiceVerification verification,
  }) : _commands = commands,
       _verification = verification;

  /// Explicit native unregistration capability.
  final MacOsServiceCommands _commands;

  /// Bounded native registration verification.
  final MacOsServiceVerification _verification;

  /// Retires the inactive registration described by [observed].
  ///
  /// Returns confirmed absence evidence without mutation when the
  /// service is already unregistered.
  ///
  /// Active or unrecognized services prevent native mutation.
  Future<MacOsRegistrationRetirementEvidence> retire(
    MacOsServiceObservation observed,
  ) async {
    observed.require_configuration();

    // Native bootout can terminate an executing process.
    // Retirement must therefore establish managed inactivity
    // before requesting removal of an existing registration.
    observed.require_stopped();

    if (!observed.require_registration()) {
      return (observed: observed, bootout_result: null);
    }

    final result = await _commands.bootout();

    // Successful command execution alone is insufficient.
    // Subsequent configuration mutation requires confirmed
    // native registration absence.
    final current = await _verification.wait_for_unregistered();

    return (observed: current, bootout_result: result);
  }
}
