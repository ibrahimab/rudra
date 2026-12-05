import 'command_contribution.dart';

/// A feature's explicit contribution to the shared command registry.
///
/// A module describes its command tree without invoking command factories,
/// performing I/O or acquiring execution resources. The registry selects
/// available contributions before requesting commands from their factories.
///
/// The SDK remains independent of the CLI. Modules adapt the SDK and other
/// application capabilities to the command layer.
///
/// Example:
/// ```dart
/// import 'package:rudra_cli/rudra_cli.dart';
/// import 'package:rudra_cli/src/features/about/cli/about_cli_module.dart';
///
/// void main() {
///   final out = StringBuffer();
///
///   final cli = RudraCli()..register_module(AboutCliModule.product(output: out));
///   // returns: RudraCli
/// }
/// ```
abstract interface class RudraCliModule {
  /// Nonblank identifier unique within an invocation.
  ///
  /// Example: `rudra.product.explorer`.
  String get module_id;

  /// Describes at least one command, with names and aliases unique per level.
  Iterable<CommandContribution> get commands;
}
