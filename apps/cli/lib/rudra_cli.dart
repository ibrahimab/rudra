/// Public API of Rudra's modular CLI framework.
///
/// The framework selects commands by build profile and owns registration,
/// execution and application process exit statuses.
library;

export 'src/core/cli/cli_build_profile.dart' show CliBuildProfile;
export 'src/core/cli/command_contribution.dart'
    show CommandAvailability, CommandContribution;
export 'src/core/cli/rudra_cli_module.dart' show RudraCliModule;
export 'src/core/cli/rudra_exit_code.dart' show RudraExitCode;
export 'src/rudra_cli.dart' show RudraCli;
