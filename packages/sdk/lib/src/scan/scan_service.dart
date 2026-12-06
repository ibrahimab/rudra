import 'package:rudra_analysis/rudra_analysis.dart';
import 'package:rudra_traversal/rudra_traversal.dart';
import 'package:rudra_communication/rudra_communication.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';

import '../client/client_connection.dart';
import '../diagnostics/inspection_diagnostics_state_codec.dart';
import '../filesystem/messaging/serialization/filesystem_entry_codec.dart';
import '../filesystem/messaging/serialization/inspection_issue_codec.dart';
import '../messaging/application_request_context.dart';
import '../messaging/application_request_handler_module.dart';
import '../telemetry/telemetry_state_codec.dart';
import 'scan_models.dart';

part 'scan_messaging.dart';

/// Connected access to the host's read-only scan capability.
///
/// Identities are scoped to the admitting session. Reconnect does not repeat
/// admission or restore a prior execution.
///
/// Example:
/// ```dart
/// // sdk is an authenticated RudraSdk.
/// final accepted = await sdk.scans.start(TargetPath('/workspace'));
/// if (accepted.id case final id?) {
///   final snapshot = await sdk.scans.read(id);
///   print(snapshot.status);
/// }
/// ```
final class ScanService {
  /// Borrows the SDK's authenticated [connection].
  const ScanService({required ClientConnection connection})
    : _connection = connection;

  /// SDK-owned connection shared across feature services.
  final ClientConnection _connection;

  /// Asks the host to start scanning [base] and returns admission promptly.
  ///
  /// Transport failures propagate. A rejected request carries no identity.
  Future<ScanSnapshot> start(TargetPath base) =>
      _send(_ScanAction.start, base.value);

  /// Obtains the latest snapshot for a session-owned scan [id].
  Future<ScanSnapshot> read(String id) => _send(_ScanAction.read, id);

  /// Requests cooperative cancellation of session-owned scan [id].
  Future<ScanSnapshot> cancel(String id) => _send(_ScanAction.cancel, id);

  /// Sends one authenticated operation without application retries.
  Future<ScanSnapshot> _send(_ScanAction action, String argument) async =>
      (await _connection.request(_ScanRequest(action, argument))).snapshot;
}
