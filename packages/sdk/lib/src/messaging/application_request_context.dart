import 'package:rudra_communication/rudra_communication.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';

import '../scan/scan_application.dart';
import '../prune/prune_gatekeeper.dart';

import '../workflow/application/workflow_application.dart';

import '../state/publication/state_publication.dart';
import '../state/rudra_state.dart';

import '../filesystem/messaging/list/filesystem_list_handlers.dart';

/// Validates a requested workflow establishment against trusted
/// target configuration.
///
/// [root] preserves the original target-native filesystem path.
///
/// Implementations throw [ArgumentError] for invalid target-native root syntax.
///
/// Validation must not establish workflow state, submit commands
/// or perform cleanup operations.
///
/// Host composition validates the requested target root before attaching
/// authoritative target identity to a Start request.
typedef WorkflowStartValidator = void Function(TargetPath root);

/// Trusted application capabilities available to request handlers.
///
/// All handlers share the same retained application and authenticated
/// owner. Target-specific validation is supplied by host composition.
///
/// The context performs no application execution during construction.
///
/// Host composition supplies the shared workflow `runtime`, owner-scoped
/// `persistence`, `identity_provider`, and `trusted_os_user_id`. Use
/// `target_id`, `inspector`, and `validate_target_root` from the same target
/// configuration. The state publisher and its fresh read callback supply
/// `publication` and `read_composite_state`.
///
/// Example:
/// ```dart
/// final workflow_application = WorkflowApplication(
///   runtime: runtime,
///   persistence: persistence,
///   identity_provider: identity_provider,
///   os_user_id: trusted_os_user_id,
/// );
/// final filesystem_application = FilesystemApplication(
///   target_id: target_id,
///   inspector: inspector,
/// );
/// final filesystem_handlers = FilesystemListHandlers(
///   application: filesystem_application,
/// );
/// final context = ApplicationRequestContext(
///   application: workflow_application,
///   publication: publication,
///   read_state: read_composite_state,
///   target_id: filesystem_application.target_id,
///   validate_start: validate_target_root,
///   filesystem_handlers: filesystem_handlers,
/// );
/// ```
final class ApplicationRequestContext {
  /// Binds request handlers to trusted application capabilities.
  ///
  /// [application] supplies authoritative application execution.
  /// [publication] supplies verified composite state subscriptions
  /// composed for the same owner.
  /// [read_state] obtains a fresh authoritative composite through the same
  /// publication lifecycle.
  /// [target_id] supplies the host's configured filesystem identity.
  /// [validate_start] supplies trusted target-specific validation
  /// before an explicit workflow establishment is accepted.
  /// [filesystem_handlers] supplies authoritative filesystem request
  /// execution and session-owned inspection coordination.
  /// [scans] and [pruning] optionally supply authoritative feature operations.
  const ApplicationRequestContext({
    required this.application,
    required this.publication,
    required this.read_state,
    required this.target_id,
    required this.validate_start,
    required this.filesystem_handlers,
    this.scans,
    this.pruning,
  });

  /// Authoritative owner-scoped workflow application.
  final WorkflowApplication application;

  /// Host-owned publication of verified composite application state.
  ///
  /// Shares the retained workflow application's owner scope.
  final StatePublication publication;

  /// Reads a fresh authoritative composite state for the authenticated owner.
  ///
  /// Restoration or publication availability failures propagate.
  final Future<RudraState> Function() read_state;

  /// Authoritative target identifier used for workflow establishment.
  final String target_id;

  /// Trusted target-native root validation capability.
  final WorkflowStartValidator validate_start;

  /// Host-owned filesystem inspection lifecycle and request execution.
  ///
  /// Retains inspection resources across authenticated requests
  /// until their disposal has been confirmed.
  final FilesystemListHandlers filesystem_handlers;

  /// Session-owned scanning capability when configured by the host.
  final ScanApplication? scans;

  /// Owner-scoped pruning gatekeeper when configured by the host.
  final PruneGatekeeper? pruning;

  /// Verifies that [session] belongs to this application's owner.
  ///
  /// Throws [StateError] before application execution when the
  /// authenticated peer identity disagrees with the retained owner.
  void require_authorized_peer(MessageSession session) {
    if (session.os_user_id != application.os_user_id) {
      throw StateError('Authenticated peer does not own this application.');
    }
  }
}
