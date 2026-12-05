import 'dart:io';

import 'package:rudra_sdk/rudra_sdk.dart';

import '../install/host_installation.dart';

import 'macos/macos_host_installer.dart';

/// Composes an explicitly requested local host installation.
///
/// [username] identifies the intended operating-system user.
/// [bundle_directory] optionally identifies existing compiled artifacts.
///
/// Returns the configured installation application without performing
/// native resource mutation.
///
/// Example
///
/// An install command supplies the selected username and explicit production
/// bundle path. The factory composes the platform installation before any step
/// is applied.
typedef HostInstallationFactory = Future<HostInstallation> Function({
  String? username,
  HostRemovalScope? removal_scope,
  String? bundle_directory,
});

/// Selects the native installation composition for the current platform.
///
/// [username] identifies the explicitly intended operating-system user.
/// [bundle_directory] optionally supplies the existing executable bundle.
///
/// Returns the configured installation application.
///
/// Throws [UnsupportedError] when the current platform has no native
/// installation implementation. Native identity resolution failures propagate.
///
/// Run on macOS with the local account and installation prerequisites
/// available. Replace alice with the intended account.
///
/// ```dart
/// import 'package:rudra_host/rudra_host.dart';
///
/// Future<void> main() async {
///   final installation = await compose_local_host_installation(username: 'alice');
///   // returns: HostInstallation
///
///   final verification = await installation.verify(); // returns: HostInstallPlan
///   print(verification.is_satisfied);
///   // prints: true when all selected installation requirements are satisfied
/// }
/// ```
Future<HostInstallation> compose_local_host_installation({
  String? username,
  HostRemovalScope? removal_scope,
  String? bundle_directory,
}) async {
  if (!Platform.isMacOS) {
    throw UnsupportedError(
      'Native host installation is unavailable for this platform.',
    );
  }

  return compose_macos_host_installation(
    username: username,
    removal_scope: removal_scope,
    bundle_directory: bundle_directory,
  );
}
