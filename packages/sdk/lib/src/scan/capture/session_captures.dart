part of '../scan_service.dart';

/// Owned exclusively by one authenticated session. Captures survive ordinary
/// scan replacement long enough to collect a bounded number of terminal batches.
final class _SessionCaptures {
  static const record_limit = 256;
  static const _slot_limit = 4;
  final _slots = <String, _CaptureSlot>{};
  bool _closed = false;
  bool get is_closed => _closed;

  Future<ScanSnapshot> start(
    ScanApplication scans,
    TargetPath base,
    MessageSession session,
    String capture_id,
    List<String>? selected,
    ScanCaptureSchema schema,
  ) async {
    if (_closed) return const ScanSnapshot(status: ScanStatus.unavailable);
    final types = selected
        ?.map(schema.interest)
        .whereType<TelemetryRecordType>()
        .toList();
    final reporter = scans.instrumentation.telemetry.reporter(
      types: types,
      capacity: record_limit,
    );
    try {
      final admission = await reporter.run(() {
        if (types?.length != selected?.length) {
          scans.instrumentation.telemetry.note_failure(
            TelemetryFailure.representation,
          );
        }
        return scans.start(base, session);
      });
      final scan_id = admission.id;
      if (_closed || scan_id == null) {
        await reporter.cancel();
        return admission;
      }
      // A pinned session can have only one executing scan. Keep a small
      // history of undelivered terminal batches for rapid sequential scans.
      if (_slots.length == _slot_limit) {
        _slots.remove(_slots.keys.first)!.reporter.cancel();
      }
      final slot = _CaptureSlot(capture_id, reporter);
      _slots[scan_id] = slot;
      reporter.report().then((report) => slot.result = report);
      return admission;
    } catch (_) {
      await reporter.cancel();
      rethrow;
    }
  }

  _CaptureBatch read(_CaptureRead request) {
    final slot = _slots[request.scan_id];
    if (slot == null || slot.capture_id != request.capture_id) {
      return const _CaptureBatch(_BatchStatus.unavailable);
    }
    if (request.release) {
      _slots.remove(request.scan_id);
      slot.reporter.cancel();
      return const _CaptureBatch(_BatchStatus.unavailable);
    }
    final report = slot.result;
    if (report == null) return const _CaptureBatch(_BatchStatus.pending);
    _slots.remove(request.scan_id);
    return _CaptureBatch(
      _BatchStatus.ready,
      records: report.records<TelemetryRecord>().toList(),
      failures: report.failures,
    );
  }

  void close() {
    _closed = true;
    for (final slot in _slots.values) {
      slot.reporter.cancel();
    }
    _slots.clear();
  }
}

final class _CaptureSlot {
  _CaptureSlot(this.capture_id, this.reporter);
  final String capture_id;
  final TelemetryReporter reporter;
  TelemetryReport? result;
}
