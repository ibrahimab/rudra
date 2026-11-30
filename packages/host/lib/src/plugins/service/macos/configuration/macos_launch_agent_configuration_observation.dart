import 'package:rudra_platform_macos/rudra_platform_macos.dart';

import '../macos_launch_agent_configuration.dart';

/// Read-only observation of the managed LaunchAgent configuration.
///
/// [path] identifies the resolved configuration location.
/// [configuration] is null only when managed configuration is absent.
///
/// Incompatible resources and unsuccessful native inspections
/// propagate as failures instead of being represented as absence.
typedef MacOsLaunchAgentConfigurationObservation = ({
  String path,
  MacOsLaunchAgentConfiguration? configuration,
});

/// Native configuration snapshot retaining filesystem identity.
///
/// [path] identifies the resolved managed configuration location.
/// [directory] describes the LaunchAgents directory when present.
/// [file] describes the recognized managed configuration when present.
/// [configuration] retains the recognized immutable configuration.
///
/// A snapshot describes previously observed resources. It does not
/// authorize subsequent filesystem mutation without revalidation.
typedef MacOsLaunchAgentConfigurationSnapshot = ({
  String path,
  DarwinStatSnapshot? directory,
  DarwinStatSnapshot? file,
  MacOsLaunchAgentConfiguration? configuration,
});
