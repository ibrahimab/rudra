/// Determines which command contributions a CLI invocation can register.
///
/// ```dart
/// import 'package:rudra_cli/rudra_cli.dart';
///
/// void main() {
///   final profile = CliBuildProfile.production; // returns: CliBuildProfile.production
///   assert(profile == CliBuildProfile.production); // expected: true
/// }
/// ```
enum CliBuildProfile {
  /// Registers commands available to installed Rudra users.
  production,

  /// Also registers commands intended for repository development.
  development,
}

/// Profile selected by Dart's compile-time environment.
///
/// The repository launcher supplies `--define=rudra.development=true`.
/// The production bundle is built with Dart's default compile environment.
const cli_build_profile = bool.fromEnvironment('rudra.development')
    ? CliBuildProfile.development
    : CliBuildProfile.production;
