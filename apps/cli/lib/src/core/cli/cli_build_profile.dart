/// Determines which command contributions a CLI invocation can register.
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
