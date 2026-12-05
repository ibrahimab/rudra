import 'dart:io';

import 'package:rudra_cli/rudra_cli.dart';
import 'package:rudra_cli/rudra_cli_composition.dart';
import 'package:rudra_host/rudra_host.dart';

/// Dispatches installed host entrypoints or a public CLI invocation.
///
/// Dart selects command availability at build time. For development, the
/// repository launcher selects the development profile from the checkout.
///
/// Example:
/// ```bash
/// ./rudra playground
/// dart run apps/cli/bin/rudra.dart about
/// ```
Future<void> main(List<String> arguments) async {
  final internal_status = await run_local_host_entrypoint(arguments);
  if (internal_status != null) {
    exitCode = internal_status;
    return;
  }

  if (cli_build_profile == CliBuildProfile.development) {
    final repo_root = Directory.current.absolute.path;
    if (!File('$repo_root/apps/cli/pubspec.yaml').existsSync() ||
        !File('$repo_root/packages/sdk/pubspec.yaml').existsSync()) {
      stderr.writeln(
        'Rudra development commands must run from the repository root.',
      );
      exitCode = RudraExitCode.missing_input.value;
      return;
    }
  }

  exitCode = await compose_cli().run(arguments);
}
