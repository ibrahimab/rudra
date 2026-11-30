import '../../lifecycle/service_operation_step.dart';

import '../native/macos_service_verification.dart';

import 'macos_service_start_context.dart';

/// Confirms managed native process execution after startup.
///
/// Does not establish application initialization or authenticated
/// SDK communication.
///
/// Example:
/// ```dart
/// final step = MacOsVerifyServiceStart(
///   verification: verification,
/// );
///
/// final verified_context = await step.execute(activated_context);
///
/// assert(verified_context.observed.registration.running == true);
/// ```
final class MacOsVerifyServiceStart
    implements ServiceOperationStep<MacOsServiceStartContext> {
  /// Creates startup verification using [verification].
  const MacOsVerifyServiceStart({
    required MacOsServiceVerification verification,
  }) : _verification = verification;

  /// Bounded native process verification.
  final MacOsServiceVerification _verification;

  /// Confirms managed execution and returns updated [context] evidence.
  ///
  /// Unconfirmed execution and native failures propagate.
  @override
  Future<MacOsServiceStartContext> execute(
    MacOsServiceStartContext context,
  ) async {
    final observed = await _verification.wait_for_running();

    // Successful startup requires the managed definition to remain
    // installed as well as native process execution being observed.
    observed.require_installed();

    return (
      observed: observed,
      bootstrap_result: context.bootstrap_result,
      kickstart_result: context.kickstart_result,
    );
  }
}
