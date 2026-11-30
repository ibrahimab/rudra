import 'macos_service_observation.dart';
import 'macos_service_observer.dart';

/// Confirms native lifecycle outcomes through bounded observations.
///
/// Verification never repeats a mutating native operation.
///
/// Transitional and unknown execution conditions may receive
/// subsequent read-only observations. Incompatible resources
/// immediately prevent successful verification.
///
/// Native execution does not establish application readiness.
///
/// Example:
/// ```dart
/// final verification = MacOsServiceVerification(
///   observer: observer,
/// );
///
/// final observed = await verification.wait_for_running();
/// print(observed.registration.pid);
/// ```
final class MacOsServiceVerification {
  /// Creates inactive verification using [observer].
  ///
  /// [timeout] limits the observation window.
  /// [interval] determines the delay between observations.
  /// [maximum_attempts] independently bounds observation count.
  /// [delay] optionally substitutes the inter-observation delay.
  ///
  /// A native observation already in progress may complete after
  /// the observation window. Individual launchctl commands have
  /// their own execution deadline.
  MacOsServiceVerification({
    required MacOsServiceObserver observer,
    this.timeout = const Duration(seconds: 10),
    this.interval = const Duration(milliseconds: 250),
    this.maximum_attempts = 20,
    Future<void> Function(Duration)? delay,
  }) : _observer = observer,
       _delay = delay ?? ((duration) => Future<void>.delayed(duration)) {
    _validate_verification_policy();
  }

  /// Read-only native service observation capability.
  final MacOsServiceObserver _observer;

  /// Maximum elapsed verification observation window.
  final Duration timeout;

  /// Delay between unsuccessful observations.
  final Duration interval;

  /// Maximum number of read-only observations.
  final int maximum_attempts;

  /// Executes an inter-observation delay.
  final Future<void> Function(Duration) _delay;

  /// Waits for recognized registration and known execution state.
  ///
  /// Used after explicit registration before deciding whether
  /// another activation request is necessary.
  Future<MacOsServiceObservation> wait_for_registration() => _wait(
    description: 'managed service registration',
    accept: _has_confirmed_registration,
  );

  /// Waits for recognized managed process execution.
  ///
  /// Does not establish authenticated application connectivity.
  Future<MacOsServiceObservation> wait_for_running() => _wait(
    description: 'managed process execution',
    accept: _has_confirmed_execution,
  );

  /// Waits for confirmed managed process inactivity.
  ///
  /// Confirmed registration absence also establishes that
  /// no process remains registered under the managed service.
  Future<MacOsServiceObservation> wait_for_stopped() => _wait(
    description: 'managed process termination',
    accept: _has_confirmed_inactivity,
  );

  /// Waits for confirmed native registration absence.
  Future<MacOsServiceObservation> wait_for_unregistered() => _wait(
    description: 'managed service unregistration',
    accept: (observed) => observed.registration.registered == false,
  );

  /// Determines whether [observed] establishes native registration
  /// with a known process execution condition.
  ///
  /// Registration alone is insufficient when the caller must decide
  /// whether an explicit activation request is necessary.
  ///
  /// The verification loop separately establishes compatibility.
  bool _has_confirmed_registration(MacOsServiceObservation observed) {
    return observed.registration.registered == true &&
        observed.registration.running != null;
  }

  /// Determines whether [observed] establishes registered native
  /// process execution.
  ///
  /// Does not establish application readiness.
  ///
  /// The verification loop separately establishes compatibility.
  bool _has_confirmed_execution(MacOsServiceObservation observed) {
    return observed.registration.registered == true &&
        observed.registration.running == true;
  }

  /// Determines whether [observed] establishes managed inactivity.
  ///
  /// Confirmed registration absence or confirmed stopped execution
  /// satisfies this condition.
  ///
  /// Unknown process execution alone does not establish inactivity.
  bool _has_confirmed_inactivity(MacOsServiceObservation observed) {
    return observed.registration.registered == false ||
        observed.registration.running == false;
  }

  /// Performs bounded native observations until [accept] confirms
  /// the requested lifecycle condition.
  ///
  /// [description] identifies the expected outcome for diagnostics.
  ///
  /// Returns the observation establishing the requested condition.
  ///
  /// The first observation is always attempted. Subsequent
  /// observations are limited by the configured elapsed observation
  /// window and maximum attempt count.
  ///
  /// Configuration conflicts and incompatible native registrations
  /// fail immediately.
  ///
  /// Unknown native conditions may receive subsequent read-only
  /// observations but never authorize mutation.
  ///
  /// Throws when the requested condition remains unconfirmed.
  ///
  /// An observation already in progress is allowed to complete.
  Future<MacOsServiceObservation> _wait({
    required String description,
    required bool Function(MacOsServiceObservation) accept,
  }) async {
    final stopwatch = Stopwatch()..start();

    late MacOsServiceObservation last;

    for (var attempt = 0; attempt < maximum_attempts; attempt++) {
      // Always permit the initial observation. The elapsed window
      // determines whether subsequent observations may begin.
      if (attempt > 0 && stopwatch.elapsed >= timeout) {
        break;
      }

      last = await _observer.observe();

      _require_compatible_observation(last);

      if (accept(last)) {
        return last;
      }

      // Do not delay when no additional observation is permitted.
      if (_observation_limit_reached(
        completed_attempts: attempt + 1,
        elapsed: stopwatch.elapsed,
      )) {
        break;
      }

      await _wait_before_next_observation(stopwatch);
    }

    _throw_unconfirmed_outcome(description: description, observed: last);
  }

  /// Rejects incompatible resource evidence in [observed].
  ///
  /// Configuration conflicts must propagate immediately.
  ///
  /// Existing native registrations require recognized compatibility.
  ///
  /// Unknown registration conditions may receive subsequent read-only
  /// observations because the native service may be transitioning.
  ///
  /// This validation does not establish that the requested lifecycle
  /// outcome has completed.
  void _require_compatible_observation(MacOsServiceObservation observed) {
    observed.require_configuration();

    if (observed.registration.registered == true) {
      observed.require_registration();
    }
  }

  /// Determines whether the bounded observation policy is exhausted.
  ///
  /// [completed_attempts] identifies the number of observations
  /// already completed.
  ///
  /// [elapsed] describes the elapsed verification observation window.
  ///
  /// Returns true when either independent observation limit has
  /// been reached.
  bool _observation_limit_reached({
    required int completed_attempts,
    required Duration elapsed,
  }) {
    return completed_attempts >= maximum_attempts || elapsed >= timeout;
  }

  /// Delays before another read-only native observation.
  ///
  /// [stopwatch] retains the elapsed verification observation window.
  ///
  /// Limits the delay to the remaining observation time rather than
  /// introducing an unnecessary full interval near the deadline.
  ///
  /// Does not execute or retry native mutations.
  Future<void> _wait_before_next_observation(Stopwatch stopwatch) async {
    final remaining = timeout - stopwatch.elapsed;

    if (remaining <= Duration.zero) {
      return;
    }

    final duration = interval < remaining ? interval : remaining;

    await _delay(duration);
  }

  /// Reports an unconfirmed native lifecycle outcome.
  ///
  /// [description] identifies the requested native condition.
  ///
  /// [observed] retains the final available native evidence.
  ///
  /// Original unsuccessful native registration diagnostics take
  /// precedence over a generic verification failure.
  ///
  /// Otherwise throws [StateError] describing the unconfirmed
  /// lifecycle condition and the final observed process evidence.
  ///
  /// This operation never initiates another native mutation.
  Never _throw_unconfirmed_outcome({
    required String description,
    required MacOsServiceObservation observed,
  }) {
    observed.require_registration();

    throw StateError(
      'Unable to confirm $description. '
      'Last observed registration: ${observed.registration.registered}; '
      'execution: ${observed.registration.running}; '
      'PID: ${observed.registration.pid}.',
    );
  }

  /// Validates the configured native verification policy.
  ///
  /// Verification requires a positive observation window and at least
  /// one observation attempt.
  ///
  /// A zero observation interval is supported, particularly for
  /// deterministic isolated testing. Negative intervals are invalid.
  ///
  /// Throws [ArgumentError] when the configured bounds cannot
  /// establish a valid observation policy.
  void _validate_verification_policy() {
    if (timeout <= Duration.zero ||
        interval < Duration.zero ||
        maximum_attempts <= 0) {
      throw ArgumentError('Invalid native service verification policy.');
    }
  }
}
