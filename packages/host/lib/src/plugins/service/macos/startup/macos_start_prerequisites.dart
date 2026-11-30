import '../native/macos_service_observation.dart';

/// Establishes native prerequisites for managed service activation.
///
/// Configuration validity, native activation policy and registration
/// ownership must be established before requesting execution.
///
/// The existing executable bundle and independent host execution
/// ownership are validated when activation is necessary.
///
/// No service mutation is performed by this capability.
///
/// Example:
/// ```dart
/// final prerequisites = MacOsStartPrerequisites(
///   require_executable: require_installed_bundle,
///   is_host_owned: host_probe.is_owned,
/// );
///
/// final observed = await observer.observe();
/// await prerequisites.validate(observed);
/// ```
final class MacOsStartPrerequisites {
  /// Creates startup prerequisites.
  ///
  /// [require_executable] validates the installed production bundle.
  /// [is_host_owned] observes exclusive host execution ownership
  /// without retaining it after returning.
  const MacOsStartPrerequisites({
    required Future<void> Function() require_executable,
    required Future<bool> Function() is_host_owned,
  }) : _require_executable = require_executable,
       _is_host_owned = is_host_owned;

  /// Validates the installed production executable bundle.
  final Future<void> Function() _require_executable;

  /// Observes independent exclusive host execution ownership.
  final Future<bool> Function() _is_host_owned;

  /// Validates [observed] before managed activation.
  ///
  /// Already executing managed services do not require another
  /// executable launch or foreground ownership probe.
  ///
  /// Throws when configuration, policy or native execution cannot
  /// be established safely, or another host retains ownership.
  Future<void> validate(MacOsServiceObservation observed) async {
    // Native activation requires an installed definition and an
    // activation policy that explicitly permits execution.
    observed.require_installed();

    if (!observed.require_enabled()) {
      throw StateError('Managed service activation is disabled.');
    }

    // A recognized executing service does not require another
    // executable launch or independent host ownership probe.
    if (observed.require_running()) {
      return;
    }

    await _require_executable();

    // Host ownership may belong to an independently started
    // foreground process rather than the managed native service.
    // Do not initiate competing native execution when observed.
    if (await _is_host_owned()) {
      throw StateError('Another Rudra host already owns native execution.');
    }
  }
}
