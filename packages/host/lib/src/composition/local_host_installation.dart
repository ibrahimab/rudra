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
/// Example:
/// ```dart
/// final installation = await compose_local_host_installation(
///   username: 'alice',
/// );
///
/// final verification = await installation.verify();
/// print(verification.is_satisfied);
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
