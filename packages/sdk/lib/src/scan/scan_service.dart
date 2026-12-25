import 'dart:async';
import 'dart:convert';

import 'package:rudra_analysis/rudra_analysis.dart';
import 'package:rudra_communication/rudra_communication.dart';
import 'package:rudra_events/rudra_events.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_telemetry/rudra_telemetry.dart';
import 'package:rudra_traversal/rudra_traversal.dart';
import 'package:uuid/uuid.dart';

import '../client/client_connection.dart';
import '../diagnostics/inspection_diagnostics_state_codec.dart';
import '../filesystem/messaging/serialization/filesystem_entry_codec.dart';
import '../filesystem/messaging/serialization/inspection_issue_codec.dart';
import '../messaging/application_request_context.dart';
import '../messaging/application_request_handler_module.dart';
import '../progress/progress_state_codec.dart';
import 'capture/scan_capture_schema.dart';
import 'scan_application.dart';
import 'scan_models.dart';

part 'scan_messaging.dart';
part 'capture/scan_capture_transfer.dart';
part 'capture/session_captures.dart';
part 'capture/connected_scan_capture.dart';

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
  /// [events] receives rejected admissions observed on this connection.
  /// [telemetry] enables opt-in session-bound recording. [capture_schema]
  /// selects the wire record types supported by both peers.
  ScanService({
    required ClientConnection connection,
    Telemetry? telemetry,
    EventPublishers? events,
    ScanCaptureSchema? capture_schema,
  }) : _connection = connection,
       _admission = _ConnectedScanAdmission(
         connection,
         telemetry,
         capture_schema ?? ScanCaptureSchema.standard,
         events?.publisher<ScanSnapshot>(),
       );

  final _ConnectedScanAdmission _admission;

  /// SDK-owned connection shared across feature services.
  final ClientConnection _connection;

  /// Asks the host to start scanning [base] and returns admission promptly.
  ///
  /// Transport failures propagate. A rejected request carries no identity.
  Future<ScanSnapshot> start(TargetPath base) => _admission.start(base);

  /// Waits for admitted telemetry transfers. SDK shutdown calls this after
  /// closing its session so disconnected captures settle before disposal.
  Future<void> drain_captures() => _admission.drain();

  /// Obtains the latest snapshot for a session-owned scan [id].
  Future<ScanSnapshot> read(String id) => _send(_ScanAction.read, id);

  /// Requests cooperative cancellation of session-owned scan [id].
  Future<ScanSnapshot> cancel(String id) => _send(_ScanAction.cancel, id);

  /// Sends one authenticated operation without application retries.
  Future<ScanSnapshot> _send(_ScanAction action, String argument) async =>
      (await _connection.request(_ScanRequest(action, argument))).snapshot;
}
