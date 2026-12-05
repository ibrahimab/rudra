import 'package:rudra_sdk/rudra_sdk.dart';

import '../host_executable_bundle.dart';
import 'macos_executable_bundle_provisioner.dart';

/// Establishes the shared production executable bundle.
///
/// Installation consumes existing compiled artifacts rather than
/// invoking development tooling.
///
/// The executable bundle is shared by all installed Rudra users.
/// Ordinary per-user uninstallation retains it.
///
/// Point the fixture path at a previously built and trusted production bundle
/// before running the plan.
///
/// ```dart
/// import 'dart:io';
///
/// import 'package:rudra_host/src/install/steps/executable/host_executable_bundle.dart';
/// import 'package:rudra_host/src/install/steps/executable/macos/macos_executable_bundle_install_step.dart';
/// import 'package:rudra_host/src/install/steps/executable/macos/macos_executable_bundle_provisioner.dart';
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// Future<void> main() async {
///   final bundle = HostExecutableBundle(
///     directory: Directory('/workspace/build/Rudra.app'),
///   ); // returns: HostExecutableBundle
///
///   final step = MacOsExecutableBundleInstallStep(
///     source: bundle,
///     provisioner: const MacOsExecutableBundleProvisioner(),
///   ); // returns: MacOsExecutableBundleInstallStep
///
///   final installer = HostInstaller(steps: [step]); // returns: HostInstaller
///   final plan = await installer.plan(); // returns: HostInstallPlan
/// }
/// ```
final class MacOsExecutableBundleInstallStep implements HostInstallStep {
  /// Creates an inactive executable bundle contribution.
  ///
  /// [source] supplies the existing compiled bundle. It may be
  /// omitted when verifying an already installed bundle's structure
  /// or performing ordinary per-user uninstallation.
  ///
  /// [allow_missing_source] permits a read-only startup plan before consent.
  /// [provisioner] supplies native bundle inspection and mutation.
  const MacOsExecutableBundleInstallStep({
    HostExecutableBundle? source,
    bool allow_missing_source = false,
    Future<void> Function()? before_publish,
    MacOsExecutableBundleProvisioner provisioner =
        const MacOsExecutableBundleProvisioner(),
  }) : _source = source,
       _allow_missing_source = allow_missing_source,
       _provisioner = provisioner,
       _before_publish = before_publish;

  /// Explicitly supplied compiled executable bundle source.
  final HostExecutableBundle? _source;

  final bool _allow_missing_source;
  final Future<void> Function()? _before_publish;

  /// Native executable bundle provisioning capability.
  final MacOsExecutableBundleProvisioner _provisioner;

  /// Stable installation responsibility identifier.
  static const step_id = 'executable.bundle';

  /// Returns the registered installation responsibility.
  @override
  String get id => step_id;

  /// Executable installation has no storage or user prerequisites.
  @override
  Set<String> get prerequisites => const {};

  /// Inspects executable bundle state for [operation].
  ///
  /// Returns satisfied, change-required or blocked evidence.
  ///
  /// Source-free verification establishes installed filesystem
  /// structure and security metadata, not content equivalence.
  ///
  /// Ordinary uninstallation retains the machine-wide bundle.
  ///
  /// Performs no native mutation.
  @override
  Future<HostInstallInspection> inspect(HostInstallOperation operation) async {
    if (operation == HostInstallOperation.uninstall) {
      return const HostInstallInspection(
        disposition: HostInstallDisposition.satisfied,
        description: 'The shared executable bundle is retained.',
      );
    }

    try {
      final satisfied = await _provisioner.is_satisfied(
        _source,
        allow_missing_source: _allow_missing_source,
      );

      return HostInstallInspection(
        disposition: satisfied
            ? HostInstallDisposition.satisfied
            : HostInstallDisposition.change_required,
        description: satisfied
            ? _source == null
                  ? 'Installed executable bundle structure is valid.'
                  : 'Installed executable bundle matches its source.'
            : 'The production executable bundle must be installed.',
      );
    } on Exception catch (error) {
      return HostInstallInspection(
        disposition: HostInstallDisposition.blocked,
        description: error.toString(),
      );
    }
  }

  /// Establishes the shared production executable bundle.
  ///
  /// The native provisioner revalidates source artifacts,
  /// destination state and administrator authorization.
  ///
  /// Native installation failures propagate.
  @override
  Future<void> install() {
    return _provisioner.install(_source, before_publish: _before_publish);
  }

  /// Retains the executable bundle during per-user uninstallation.
  ///
  /// Removing machine-wide executable resources requires a separate
  /// explicitly authorized operation.
  @override
  Future<void> uninstall() async {
    // The executable may remain necessary for other Rudra users.
  }
}
