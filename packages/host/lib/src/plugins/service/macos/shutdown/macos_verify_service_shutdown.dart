import '../../lifecycle/service_operation_step.dart';

import '../native/macos_service_verification.dart';

import 'macos_service_stop_context.dart';

/// Confirms managed process termination after shutdown.
///
/// Does not acquire host execution ownership, change activation
/// policy or modify installed configuration.
///
/// Failed graceful termination does not trigger a forced fallback.
///
/// Example:
/// ```dart
/// final step = MacOsVerifyServiceShutdown(
///   verification: verification,
/// );
///
/// final verified_context = await step.execute(shutdown_context);
///
/// assert(!verified_context.observed.require_running());
/// ```
final class MacOsVerifyServiceShutdown
    implements ServiceOperationStep<MacOsServiceStopContext> {
  /// Creates shutdown verification using [verification].
  const MacOsVerifyServiceShutdown({
    required MacOsServiceVerification verification,
  }) : _verification = verification;

  /// Bounded native shutdown verification capability.
  final MacOsServiceVerification _verification;

  /// Returns updated [context] evidence confirming managed inactivity.
  ///
  /// Unconfirmed termination and native failures propagate.
  @override
  Future<MacOsServiceStopContext> execute(
    MacOsServiceStopContext context,
  ) async {
    final observed = await _verification.wait_for_stopped();

    return (observed: observed, termination_result: context.termination_result);
  }
}
