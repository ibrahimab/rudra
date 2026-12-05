import '../../../composition/product_sdk_composition.dart';

import '../application/welcome_controller.dart';
import '../presentation/bare_welcome_renderer.dart';

/// Assembles the product welcome screen and its standard renderer.
///
/// [sdk_composition] supplies the shared SDK and root when Welcome is invoked.
/// [output] and
/// [error_output] receive presentation and diagnostics, respectively.
///
/// Run on the local macOS frontend. The composition owner closes the SDK after
/// presentation.
///
/// ```dart
/// import 'dart:io';
///
/// import 'package:rudra_cli/rudra_cli_composition.dart';
/// import 'package:rudra_cli/src/features/welcome/composition/welcome_composition.dart';
///
/// Future<void> main() async {
///   final composition = ProductSdkComposition.for_current_host();
///   // returns: ProductSdkComposition
///
///   final welcome = compose_welcome(
///     sdk_composition: composition,
///     output: stdout,
///     error_output: stderr,
///   ); // returns: WelcomeController
///   try {
///     print(await welcome.show()); // prints: the welcome command’s exit code
///   } finally {
///     await composition.sdk.close();
///   }
/// }
/// ```
WelcomeController compose_welcome({
  required ProductSdkComposition sdk_composition,
  required StringSink output,
  required StringSink error_output,
}) => WelcomeController(
  connect: sdk_composition.connect,
  starting_directory: sdk_composition.working_directory,
  renderer: BareWelcomeRenderer(output: output, error_output: error_output),
);
