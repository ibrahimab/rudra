import 'dart:io';

import 'package:rudra_host/src/ownership/macos/macos_installation_ownership.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';

/// Retains a machine-wide coordination lease in an independent process.
///
/// [arguments] contains the isolated lock path and requested lock mode.
/// Reports readiness only after native acquisition succeeds.
///
/// Example:
/// ```sh
/// dart test/ownership/macos/fixtures/hold_installation.dart \
///   /private/tmp/fixture/install.lock shared
/// ```
Future<void> main(List<String> arguments) async {
  final ownership = MacOsInstallationOwnership(
    lock_path: arguments[0],
    administrator_uid: macos_effective_uid(),
  );

  final mode = DarwinLockMode.values.byName(arguments[1]);

  final lease = switch (mode) {
    DarwinLockMode.shared => await ownership.acquire_host(),
    DarwinLockMode.exclusive => await ownership.acquire_installer(),
  };

  try {
    // The parent process may attempt contention only after
    // the kernel has granted ownership to this process.
    stdout.writeln('ready');
    await stdout.flush();

    await stdin.drain<void>();
  } finally {
    await lease.release();
  }
}
