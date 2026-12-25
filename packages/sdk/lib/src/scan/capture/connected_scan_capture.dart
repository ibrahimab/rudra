part of '../scan_service.dart';

/// Selects the admission protocol at the transport boundary and pins any
/// terminal record transfer to the same authenticated session.
final class _ConnectedScanAdmission {
  _ConnectedScanAdmission(this.connection, this._telemetry, this._schema);
  final ClientConnection connection;
  final Telemetry? _telemetry;
  final ScanCaptureSchema? _schema;
  final _pending = <Future<void>>{};

  /// Waits for current transfers, including collection failures after disconnect.
  Future<void> drain() async => Future.wait(_pending.toList());

  // Poll readiness without retaining long-lived request handlers or attaching
  // a new waiter to a potentially hours-long traversal future on every poll.
  static const _poll_interval = Duration(milliseconds: 250);
  static const _delivery_chunk = 32;

  Future<ScanSnapshot> start(TargetPath base) {
    final telemetry = _telemetry;
    if (telemetry != null && telemetry.is_observed) {
      final types = (_schema ?? ScanCaptureSchema.standard).select(telemetry);
      if (telemetry.capture_id != null || (types?.isNotEmpty ?? true)) {
        return _start_capture(base, telemetry, types);
      }
    }
    return connection
        .request(_ScanRequest(_ScanAction.start, base.value))
        .then((response) => response.snapshot);
  }

  Future<ScanSnapshot> _start_capture(
    TargetPath base,
    Telemetry telemetry,
    List<String>? types,
  ) {
    final admission = Completer<ScanSnapshot>();
    final capture_id = telemetry.capture_id ?? const Uuid().v4();
    // Admit the continuation synchronously, including if the caller starts
    // finalization before the host's admission response arrives.
    final transfer = telemetry.follow(() async {
      try {
        final session = connection.require_session();
        final response = await connection.request(
          _CaptureStart(base.value, capture_id, types),
          session: session,
        );
        final scan = response.snapshot;
        final id = scan.id;
        admission.complete(scan);
        if (id == null) {
          telemetry.record(scan);
          return;
        }
        await telemetry.with_execution(
          id,
          () => _collect(telemetry, session, capture_id, id),
        );
      } catch (error, stack) {
        telemetry.observation_failure(TelemetryFailure.transport);
        if (!admission.isCompleted) admission.completeError(error, stack);
      }
    });
    _pending.add(transfer);
    transfer.whenComplete(() => _pending.remove(transfer)).ignore();
    return admission.future;
  }

  Future<void> _collect(
    Telemetry telemetry,
    MessageSession session,
    String capture_id,
    String scan_id,
  ) async {
    while (true) {
      final release = !telemetry.is_observed;
      final batch = await connection.request(
        _CaptureRead(capture_id, scan_id, release: release),
        session: session,
      );
      if (release) return;
      switch (batch.status) {
        case _BatchStatus.pending:
          await Future<void>.delayed(_poll_interval);
        case _BatchStatus.unavailable:
          telemetry.observation_failure(TelemetryFailure.transport);
          return;
        case _BatchStatus.ready:
          for (var index = 0; index < batch.records.length; index++) {
            telemetry.receive(batch.records[index]);
            // Give fast live observers a chance to drain their own mailboxes.
            if ((index + 1) % _delivery_chunk == 0) await Future<void>.value();
          }
          for (final failure in batch.failures) {
            if (failure == TelemetryFailure.cancelled ||
                failure == TelemetryFailure.operation) {
              telemetry.note_failure(failure);
            } else {
              telemetry.observation_failure(failure);
            }
          }
          return;
      }
    }
  }
}
