import 'dart:io';

import 'package:rudra_cli/rudra_product_cli.dart';
import 'package:rudra_host/rudra_host.dart';

/// Starts the production Rudra command-line application.
///
/// Constructs a product-only CLI registry and dispatches the
/// supplied arguments.
///
/// No development modules are imported by this entrypoint.
///
/// This file is the compilation root for production executables.
///
/// Example:
/// ```bash
/// dart run apps/cli/bin/rudra.dart about
/// ```
Future<void> main(List<String> arguments) async {
  final internal_status = await run_local_host_entrypoint(arguments);
  if (internal_status != null) {
    exitCode = internal_status;
    return;
  }
  final cli = compose_product_cli();

  exitCode = await cli.run(arguments);
}
