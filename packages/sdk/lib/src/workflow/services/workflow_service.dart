import 'package:rudra_target_contracts/rudra_target_contracts.dart';

import '../../client/client_connection.dart';

import '../application/outcomes/workflow_operation_outcome.dart';
import '../event_submission_receipt.dart';
import '../processing/workflow_submission_resolution.dart';

import '../messaging/start/workflow_start_request.dart';
import '../messaging/stop/workflow_stop_request.dart';
import '../messaging/submission/workflow_submission_request.dart';

/// Provides host-backed workflow operations for a configured SDK.
///
/// Translates application operations into typed requests over the
/// shared authenticated connection.
///
/// Authoritative workflow processing, persistence and business
/// validation remain the responsibility of the connected host.
///
/// Run with a reachable Rudra host and a frontend identity permitted to
/// connect. Submit only for an explicitly selected root. Reuse an operation ID
/// only when retrying the same logical submission.
///
/// ```dart
/// import 'package:rudra_sdk/rudra_sdk.dart';
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
///
/// Future<void> main() async {
///   final sdk = RudraSdk(); // returns: RudraSdk
///   await sdk.connect();
///   try {
///     final outcome = await sdk.workflows.start(
///       root: TargetPath('/workspace'),
///       idempotency_key: 'start-example-001',
///     ); // returns: WorkflowOperationOutcome
///
///     if (outcome is WorkflowOperationResolved) {
///       print(outcome.resolution.state); // prints: the resolved submission state
///     }
///   } finally {
///     await sdk.close();
///   }
/// }
/// ```
final class WorkflowService {
  /// Creates a service using the authenticated [connection].
  ///
  /// The owning SDK establishes and disposes the connection.
  /// Construction performs no application operations.
  WorkflowService({required ClientConnection connection})
    : _connection = connection;

  /// Borrowed authenticated application request capability.
  ///
  /// Connection establishment, replacement and disposal remain
  /// responsibilities of the owning SDK.
  final ClientConnection _connection;

  /// Requests workflow establishment at the specified [root].
  ///
  /// [root] preserves the requested target-native filesystem path.
  ///
  /// [idempotency_key] identifies the logical Start operation
  /// within the host's trusted durable submission scope.
  ///
  /// Returns the authoritative outcome of the requested operation,
  /// including durable rejection, quarantine or idempotency conflict.
  ///
  /// Throws [ArgumentError] for a blank operation key or
  /// [StateError] when the SDK connection is unavailable.
  /// Communication and remote execution failures propagate.
  ///
  /// A failed response does not establish whether the operation
  /// committed. Explicit retries within the same durable scope
  /// must preserve the original key and root. The host supplies its target.
  ///
  /// Run with a reachable Rudra host and a frontend identity permitted to
  /// connect. Submit only for an explicitly selected root. Reuse an operation
  /// ID only when retrying the same logical submission.
  ///
  /// ```dart
  /// import 'package:rudra_sdk/rudra_sdk.dart';
  /// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
  ///
  /// Future<void> main() async {
  ///   final sdk = RudraSdk(); // returns: RudraSdk
  ///   await sdk.connect();
  ///   try {
  ///     final outcome = await sdk.workflows.start(
  ///       root: TargetPath('/workspace'),
  ///       idempotency_key: 'start-example-001',
  ///     ); // returns: WorkflowOperationOutcome
  ///   } finally {
  ///     await sdk.close();
  ///   }
  /// }
  /// ```
  Future<WorkflowOperationOutcome> start({
    required TargetPath root,
    required String idempotency_key,
  }) async {
    final response = await _connection.request(
      WorkflowStartRequest(root: root, idempotency_key: idempotency_key),
    );

    return response.outcome;
  }

  /// Requests termination of the specified [workflow_id].
  ///
  /// [idempotency_key] identifies the logical Stop operation
  /// within the host's trusted durable submission scope.
  ///
  /// The supplied workflow identity remains fixed throughout
  /// execution, even if another workflow becomes active.
  ///
  /// Returns the authoritative outcome of the requested operation,
  /// independently of the current workflow lifecycle.
  ///
  /// Throws [ArgumentError] for blank identifiers or [StateError]
  /// when the SDK connection is unavailable.
  /// Communication and remote execution failures propagate.
  ///
  /// Explicit retries within the same durable scope must preserve
  /// both the original operation key and workflow identity.
  ///
  /// Use the connected SDK that supplied the displayed authoritative workflow.
  /// Submit only after the user selects Stop.
  ///
  /// ```dart
  /// import 'package:rudra_sdk/rudra_sdk.dart';
  ///
  /// Future<void> main() async {
  ///   Future<void> stop_selected_workflow(
  ///     RudraSdk sdk,
  ///     WorkflowSnapshot displayed_workflow,
  ///   ) async {
  ///     final outcome = await sdk.workflows.stop(
  ///       workflow_id: displayed_workflow.identity.workflow_id,
  ///       idempotency_key: 'stop-example-001',
  ///     ); // returns: WorkflowOperationOutcome
  ///   }
  /// }
  /// ```
  Future<WorkflowOperationOutcome> stop({
    required String workflow_id,
    required String idempotency_key,
  }) async {
    final response = await _connection.request(
      WorkflowStopRequest(
        workflow_id: workflow_id,
        idempotency_key: idempotency_key,
      ),
    );

    return response.outcome;
  }

  /// Retrieves the durable resolution associated with [receipt].
  ///
  /// Returns the authoritative submission resolution, or null when
  /// no matching submission is accessible within the trusted scope.
  ///
  /// Throws [StateError] when the SDK connection is unavailable.
  /// Communication, restoration and remote execution failures propagate.
  ///
  /// Querying does not submit or repeat an application operation.
  ///
  /// Run with a reachable Rudra host and a frontend identity permitted to
  /// connect. Use the receipt from that owner’s earlier submission.
  ///
  /// ```dart
  /// import 'package:rudra_sdk/rudra_sdk.dart';
  ///
  /// Future<void> main() async {
  ///   Future<void> read_outcome(
  ///     RudraSdk sdk,
  ///     EventSubmissionReceipt receipt,
  ///   ) async {
  ///     final resolution = await sdk.workflows.status_for(receipt);
  ///     // returns: WorkflowSubmissionResolution or null
  ///
  ///     print(resolution?.state);
  ///     // prints: the durable submission state or null when no resolution is available
  ///   }
  /// }
  /// ```
  Future<WorkflowSubmissionResolution?> status_for(
    EventSubmissionReceipt receipt,
  ) async {
    final response = await _connection.request(
      WorkflowSubmissionRequest(receipt: receipt),
    );

    return response.resolution;
  }
}
