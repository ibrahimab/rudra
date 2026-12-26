/// Public application-facing SDK for Rudra.
///
/// This library exposes the shared domain models, application
/// services, and platform-independent contracts consumed by
/// Rudra frontends.
///
/// CLI, Flutter, and other applications should consume SDK
/// functionality through this public library rather than
/// importing internal implementation files.
///
/// The SDK is responsible for application behavior and
/// domain policy. Concrete filesystem and persistence
/// implementations are supplied through dependency injection.
///
/// The SDK must remain independent of:
/// - CLI frameworks and terminal presentation.
/// - Flutter and graphical presentation.
/// - Platform-specific filesystem implementations.
/// - Concrete persistence implementations.
///
/// Filesystem observations are read-only and must never
/// be interpreted as authorization to modify or delete files.
///
/// Run with a reachable Rudra host and permission to inspect the chosen
/// directory on that host's target.
///
/// Example:
/// ```dart
/// final sdk = RudraSdk();
/// try {
///   await sdk.connect();
///   final listing = await sdk.filesystem.list(
///     directory: TargetPath('/Users/example'),
///   ); // returns: DirectoryListing
///   print(listing.is_complete); // prints: whether all immediate children were inspected
/// } finally {
///   await sdk.close();
/// }
/// ```
library;

/// Platform-independent target contracts.
export 'package:rudra_target_contracts/rudra_target_contracts.dart';

/// Filesystem inspection API.
export 'src/filesystem/filesystem.dart';

/// Authoritative filesystem capability composition.
export 'src/filesystem/filesystem_capabilities.dart';

/// Filesystem scope composition and immutable scope contracts.
export 'package:rudra_scope/rudra_scope.dart';

/// Pure filesystem scope resolution.
export 'package:rudra_tree_shaking/rudra_tree_shaking.dart';

/// Incremental filesystem traversal capabilities.
export 'package:rudra_traversal/rudra_traversal.dart';

/// Independent observation-driven analytical capabilities.
export 'package:rudra_analysis/rudra_analysis.dart';

/// Portable filesystem observations.
export 'package:rudra_target_contracts/rudra_target_observation.dart';

/// Composition of independent filesystem observation consumers.
export 'src/filesystem/application/compose_observation_consumers.dart';

/// Exact, non-awaiting publication independent of collection.
export 'package:rudra_events/rudra_events.dart';

/// Typed telemetry, capture and feature-owned records.
export 'package:rudra_telemetry/rudra_telemetry.dart';

export 'src/telemetry/composition/rudra_instrumentation.dart';
export 'src/telemetry/execution_sample_record.dart';
export 'src/filesystem/filesystem_telemetry.dart';
export 'src/scan/scan_telemetry.dart';
export 'src/scan/capture/scan_capture_schema.dart'
    show ScanCaptureRecordCodec, ScanCaptureSchema;
export 'src/prune/prune_telemetry.dart';
export 'src/workflow/observation/workflow_telemetry.dart';

/// Execution-local measurement and authoritative progress state.
export 'src/progress/progress.dart';

/// Execution-local inspection diagnostics and hierarchical grouping.
export 'src/diagnostics/diagnostics.dart';

/// Structured validation and independently composed validation rules.
export 'package:rudra_validation/rudra_validation.dart';

/// Workflow engine and domain API.
export 'src/workflow/workflow.dart';

/// Immutable composite SDK application state.
export 'src/state/rudra_state.dart';

export 'package:rudra_events/rudra_state.dart';

/// Portable composition of independently owned authoritative state inputs.
export 'src/state/coordination/coordinate_state.dart';
export 'src/state/coordination/state_slice_source.dart';

/// Application-state synchronization availability.
export 'src/state/observation/state_synchronization_status.dart';

/// Authoritative application-state publication and subscription contracts.
export 'src/state/publication/state_publication.dart';
export 'src/state/publication/state_publication_snapshot.dart';

/// Composite application state messaging contracts.
export 'src/state/messaging/state_messaging.dart';
export 'src/state/messaging/serialization/rudra_state_codec.dart';
export 'src/state/messaging/serialization/state_slice_codec.dart';

/// Application messaging contribution and composition contracts.
export 'src/messaging/application_messaging_module.dart';

/// Trusted application request execution and feature contributions.
export 'src/messaging/application_request_context.dart';
export 'src/messaging/application_request_handler_module.dart';
export 'src/messaging/application_message_codecs.dart';
export 'src/messaging/standard_messaging_modules.dart';

/// Portable host runtime and platform contracts.
export 'src/host/host.dart';

/// Explicit host connectivity configuration.
export 'package:rudra_communication/rudra_communication.dart'
    show ConnectionParams, LocalHostUnavailableException, MacOsUnixTransport;

export 'src/client/client_connection.dart' show ClientCommunicationFactory;

/// Main SDK application facade.
export 'src/rudra_sdk.dart';

/// Authoritative scanning and its connected, transient results.
export 'src/scan/scan_analysis.dart';
export 'src/scan/scan_application.dart';
export 'src/scan/scan_models.dart';
export 'src/scan/scan_service.dart' show ScanService;
export 'src/prune/prune_models.dart';
export 'src/prune/prune_gatekeeper.dart';
export 'src/prune/prune_ports.dart';
export 'src/prune/prune_service.dart' show PruneService;
export 'src/prune/prune_record_codec.dart';

/// Human-readable application name.
const String application_name = 'Rudra';
