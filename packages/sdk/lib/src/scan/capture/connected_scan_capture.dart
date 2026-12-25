part of '../scan_service.dart';

/// Demand is sampled at admission. Receipt means local delivery of a bounded
/// terminal batch, never distributed clock time or completion of a status read.
final class _ConnectedScanAdmission {
  _ConnectedScanAdmission(
    this.connection,
    this._telemetry,
    this._schema,
    this._transitions,
  );
  final ClientConnection connection;
  final Telemetry? _telemetry;
  final ScanCaptureSchema _schema;
  final EventPublisher<ScanSnapshot>? _transitions;
  final _pending = <Future<void>>{};

  Future<void> drain() async => Future.wait(_pending.toList());

  static const _poll_interval = Duration(milliseconds: 250);
  static const _delivery_chunk = 32;

  Future<ScanSnapshot> start(TargetPath base) async {
    final telemetry = _telemetry;
    final types = telemetry == null || !telemetry.is_observed
        ? const <String>[]
        : _schema.select(telemetry);
    if (telemetry == null || types.isEmpty) {
      final response = await connection.request(
        _ScanRequest(_ScanAction.start, base.value),
      );
      // Rejection is a local receipt even with no remote capture demand.
      if (response.snapshot.id == null)
        _transitions?.publish(response.snapshot);
      return response.snapshot;
    }
    final capture_id = const Uuid().v4();
    final interests = types.map((id) => _schema.interest(id)!).toList();
    try {
      final session = connection.require_session();
      final response = await connection.request(
        _CaptureStart(base.value, capture_id, types),
        session: session,
      );
      final scan = response.snapshot;
      final id = scan.id;
      if (id == null) {
        _transitions?.publish(scan);
        return scan;
      }
      final transfer = _collect(telemetry, session, capture_id, id, types)
          .catchError((Object error) {
            telemetry.observation_failure(
              TelemetryFailure.transport,
              types: interests,
            );
          });
      _pending.add(transfer);
      transfer.whenComplete(() => _pending.remove(transfer)).ignore();
      return scan;
    } catch (_) {
      telemetry.observation_failure(
        TelemetryFailure.transport,
        types: interests,
      );
      rethrow;
    }
  }

  Future<void> _collect(
    Telemetry telemetry,
    MessageSession session,
    String capture_id,
    String scan_id,
    List<String> types,
  ) async {
    while (true) {
      final before = types.length;
      types.removeWhere((id) => !telemetry.wants_type(_schema.interest(id)!));
      final release = types.isEmpty;
      final interests = types.map((id) => _schema.interest(id)!);
      final batch = await connection.request(
        _CaptureRead(
          capture_id,
          scan_id,
          release: release,
          restrict: !release && types.length != before ? types : null,
        ),
        session: session,
      );
      if (release) return;
      switch (batch.status) {
        case _BatchStatus.pending:
          await Future<void>.delayed(_poll_interval);
        case _BatchStatus.unavailable:
          telemetry.observation_failure(
            TelemetryFailure.transport,
            types: interests,
          );
          return;
        case _BatchStatus.ready:
          // A window can close between chunks. Mark every window receiving
          // an incomplete prefix before yielding to a live listener.
          for (var index = 0; index < batch.records.length; index++) {
            telemetry.receive(batch.records[index], execution_id: scan_id);
            // Give fast live observers a chance to drain their mailboxes.
            if ((index + 1) % _delivery_chunk == 0) {
              for (final failure in batch.failures) {
                telemetry.mark_reports(failure, types: interests);
              }
              await Future<void>.value();
            }
          }
          for (final failure in batch.failures) {
            telemetry.observation_failure(failure, types: interests);
          }
          return;
      }
    }
  }
}
