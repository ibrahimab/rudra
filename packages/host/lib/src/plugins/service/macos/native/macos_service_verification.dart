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
    if (timeout <= Duration.zero ||
        interval < Duration.zero ||
        maximum_attempts <= 0) {
      throw ArgumentError('Invalid native service verification policy.');
    }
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
    accept: (observed) =>
        observed.registration.registered == true &&
        observed.registration.running != null,
  );

  /// Waits for recognized managed process execution.
  ///
  /// Does not establish authenticated application connectivity.
  Future<MacOsServiceObservation> wait_for_running() => _wait(
    description: 'managed process execution',
    accept: (observed) =>
        observed.registration.registered == true &&
        observed.registration.running == true,
  );

  /// Waits for confirmed managed process inactivity.
  ///
  /// Confirmed registration absence also establishes that
  /// no process remains registered under the managed service.
  Future<MacOsServiceObservation> wait_for_stopped() => _wait(
    description: 'managed process termination',
    accept: (observed) =>
        observed.registration.registered == false ||
        observed.registration.running == false,
  );

  /// Waits for confirmed native registration absence.
  Future<MacOsServiceObservation> wait_for_unregistered() => _wait(
    description: 'managed service unregistration',
    accept: (observed) => observed.registration.registered == false,
  );

  /// Performs bounded observations until [accept] confirms the
  /// requested native condition.
  ///
  /// [description] identifies the expected lifecycle outcome.
  ///
  /// Returns the observation establishing the requested condition.
  ///
  /// Configuration conflicts and incompatible registrations fail
  /// immediately. Unknown conditions may receive further read-only
  /// observations but never authorize mutation.
  ///
  /// Throws when the requested condition remains unconfirmed.
  Future<MacOsServiceObservation> _wait({
    required String description,
    required bool Function(MacOsServiceObservation) accept,
  }) async {
    final stopwatch = Stopwatch()..start();

    late MacOsServiceObservation last;

    for (var attempt = 0; attempt < maximum_attempts; attempt++) {
      if (attempt > 0 && stopwatch.elapsed >= timeout) {
        break;
      }

      last = await _observer.observe();

      last.require_configuration();

      if (last.registration.registered == true) {
        last.require_registration();
      }

      if (accept(last)) {
        return last;
      }

      if (attempt + 1 == maximum_attempts || stopwatch.elapsed >= timeout) {
        break;
      }

      final remaining = timeout - stopwatch.elapsed;

      // Avoid introducing an additional full observation interval
      // after the verification deadline is nearly exhausted.
      if (remaining > Duration.zero) {
        await _delay(interval < remaining ? interval : remaining);
      }
    }

    // Preserve native failure diagnostics when registration could
    // not be established during the bounded observation window.
    last.require_registration();

    throw StateError(
      'Unable to confirm $description. '
      'Last observed registration: ${last.registration.registered}; '
      'execution: ${last.registration.running}; '
      'PID: ${last.registration.pid}.',
    );
  }
}
