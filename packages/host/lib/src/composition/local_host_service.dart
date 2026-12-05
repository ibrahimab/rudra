import 'dart:io';

import 'package:rudra_sdk/rudra_sdk.dart';

import 'macos/macos_host_service.dart';

/// Selects the explicit host lifecycle capability for the current platform.
///
/// [prepare_bundle] optionally supplies production artifacts after the user
/// consents to provisioning. Unsupported platforms throw [UnsupportedError].
///
/// An installed managed host and the intended macOS user’s login context are
/// prerequisites for stopping it.
///
/// ```dart
/// import 'package:rudra_host/rudra_host.dart';
///
/// Future<void> main() async {
///   final service = await compose_local_host_service(); // returns: HostServiceManager
///   await service.stop();
/// }
/// ```
Future<HostServiceManager> compose_local_host_service({
  Future<String?> Function()? prepare_bundle,
}) async {
  if (!Platform.isMacOS) {
    throw UnsupportedError(
      'Native host lifecycle management is unavailable for this platform.',
    );
  }
  return compose_macos_host_service(prepare_bundle: prepare_bundle);
}

/// Gives the platform implementation first dispatch of [arguments].
///
/// Returns the exit status of a recognized private entrypoint or null for a
/// public CLI invocation.
Future<int?> run_local_host_entrypoint(List<String> arguments) async {
  if (Platform.isMacOS) return run_macos_host_entrypoint(arguments);
  return null;
}
