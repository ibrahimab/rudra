import 'package:rudra_communication/rudra_communication.dart';

import 'state_read_response.dart';

/// Requests the current composite Rudra application state.
///
/// The trusted host determines the application scope associated
/// with the requesting communication peer.
///
/// The request carries no caller-supplied ownership or
/// persistence scope information.
///
/// Supply an authenticated session configured for standard SDK state messages.
///
/// ```dart
/// import 'package:rudra_communication/rudra_communication.dart';
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// Future<void> main() async {
///   Future<void> read_current_workflow(MessageSession session) async {
///     final response = await session.request(const StateReadRequest());
///     // returns: StateReadResponse
///
///     final current = response.state.workflows.current_workflow;
///     // returns: WorkflowSnapshot or null
///   }
/// }
/// ```
final class StateReadRequest implements Request<StateReadResponse> {
  /// Creates a request for the current composite application state.
  const StateReadRequest();
}
