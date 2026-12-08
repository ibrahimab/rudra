/// Public application API for the Rudra host.
///
/// Exposes host composition and lifecycle operations for integration
/// with application entrypoints, service managers and other trusted
/// execution environments.
///
/// Native platform selection and persistence composition remain
/// encapsulated within the host subsystem.
///
/// Run on macOS as the intended host user with the host's runtime and
/// shared installation resources already provisioned. The call stays
/// active until the host receives its shutdown signal.
///
/// Example:
/// ```dart
/// await run_local_host(
///   // prints: Ready for <trusted OS user ID> after host initialization
///   on_ready: (owner, workflow) => print('Ready for $owner'),
/// );
/// ```
library;

/// Configurable host application composition.
export 'src/composition/host_composition.dart';

/// Local host execution and readiness contracts.
export 'src/composition/local_host.dart';
export 'src/composition/local_host_service.dart';

/// Local host installation composition.
export 'src/composition/local_host_installation.dart';

/// Coordinated host installation application.
export 'src/install/host_installation.dart';

/// Platform-independent installation contention classification.
export 'src/install/host_installation_busy_exception.dart';

/// Listener policy values accepted by host composition.
export 'package:rudra_communication/rudra_communication.dart'
    show TransportConfiguration, TransportEndpoint, TransportRegistry;

/// Native capabilities available to trusted, isolated composition.
export 'src/identity/macos/macos_identity.dart';
export 'src/lifecycle/macos/macos_host_shutdown.dart';
export 'src/ownership/macos/macos_host_ownership_provider.dart';

/// Native service plugin available to trusted platform composition.
export 'src/plugins/service/macos/macos_host_service_plugin.dart';

/// User-directed setup for the installed macOS host's filesystem access.
export 'src/access/macos/macos_host_filesystem_access.dart';
