import 'dart:io';

import 'package:rudra_host/src/plugins/service/macos/configuration/macos_launch_agent_directory_validation.dart';
import 'package:rudra_host/src/plugins/service/macos/ownership/macos_service_operation_ownership.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';

/// Holds exclusive service operation ownership in a separate process.
///
/// [arguments] supplies the canonical disposable fixture home.
///
/// Reports readiness after native acquisition and retains ownership
/// until standard input closes.
Future<void> main(List<String> arguments) async {
  final home = arguments.single;

  final metadata = DarwinLStat().inspect(home);

  final user = (
    name: 'fixture',
    uid: macos_effective_uid(),
    primary_gid: metadata.gid,
  );

  final validation = MacOsLaunchAgentDirectoryValidation(
    user: user,
    home_directory: DarwinHomeDirectory(
      run: (executable, arguments) async => ProcessResult(
        123,
        0,
        'name: ${user.name}\n'
            'uid: ${user.uid}\n'
            'gid: ${user.primary_gid}\n'
            'dir: $home\n',
        '',
      ),
    ),
  );

  final ownership = MacOsServiceOperationOwnership(validation: validation);

  final lease = await ownership.acquire();

  try {
    stdout.writeln('ready');

    await stdout.flush();
    await stdin.drain<void>();
  } finally {
    await lease.release();
  }
}
