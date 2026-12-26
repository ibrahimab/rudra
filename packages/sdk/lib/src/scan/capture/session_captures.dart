part of '../scan_service.dart';

/// Exclusive to one authenticated session. A private event registry prevents
/// overlapping workflow commits or another session's scan entering a batch.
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
    final slot = _CaptureSlot(
      capture_id,
      scans,
      types ?? schema.interests,
      schema,
    );
    if (types?.length != selected?.length) {
      slot.collector.observation_failure(TelemetryFailure.representation);
    }
    try {
      final admission = await scans.start(
        base,
        session,
        session_events: slot.events,
      );
      final scan_id = admission.id;
      if (_closed || scan_id == null) {
        slot.close();
        return admission;
      }
      if (_slots.length == _slot_limit) {
        _slots.remove(_slots.keys.first)!.close();
      }
      _slots[scan_id] = slot;
      // Bind now, while this identity still owns the slot. Neither a status
      // read nor replacement synchronizes the collector with progress.
      unawaited(slot.seal_after(scans.observations_done(scan_id, session)));
      return admission;
    } catch (_) {
      slot.close();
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
      slot.close();
      return const _CaptureBatch(_BatchStatus.unavailable);
    }
    if (request.restrict case final ids?) {
      slot.narrow(ids);
    }
    if (slot.failed) {
      _slots.remove(request.scan_id);
      return const _CaptureBatch(_BatchStatus.unavailable);
    }
    final report = slot.result;
    if (report == null) return const _CaptureBatch(_BatchStatus.pending);
    _slots.remove(request.scan_id);
    final records = <TelemetryRecord>[];
    final failures = {...report.failures};
    for (final entry in report.entries) {
      // Only exact, still authorized wire types may leave this scope.
      if (!slot.allowed.contains(entry.record_type)) continue;
      if (entry.record.runtimeType != entry.record_type) {
        failures.add(TelemetryFailure.representation);
        continue;
      }
      records.add(entry.record);
    }
    return _CaptureBatch(
      _BatchStatus.ready,
      records: records,
      failures: failures,
    );
  }

  void close() {
    _closed = true;
    for (final slot in _slots.values) {
      slot.close();
    }
    _slots.clear();
  }
}

final class _CaptureSlot {
  _CaptureSlot(
    this.capture_id,
    ScanApplication scans,
    Iterable<TelemetryRecordType> types,
    this.schema,
  ) {
    allowed = types.map((type) => type.type).toSet();
    collector = scans.instrumentation.scan_collector(events);
    reporter = collector.reporter(
      types: types,
      capacity: _SessionCaptures.record_limit,
    );
    if (types.any((type) => !collector.wants_type(type))) {
      collector.observation_failure(TelemetryFailure.representation);
    }
  }

  bool _closed = false;

  bool failed = false;

  Future<void> seal_after(Future<void> measured) async {
    try {
      await measured;
    } catch (_) {
      if (!_closed) collector.observation_failure(TelemetryFailure.delivery);
    }
    if (_closed) return;
    // Derived samples can be published after the authoritative outcome.
    // Close only this scan's scope, then await the collector's own cut.
    events.retire();
    try {
      final sealed = await reporter.report();
      if (!_closed) result = sealed;
    } catch (_) {
      // A broken terminal transfer must resolve as observable transport loss.
      failed = true;
    } finally {
      close();
    }
  }

  final String capture_id;
  final events = EventRegistry();
  late final Telemetry collector;
  late final TelemetryReporter reporter;
  TelemetryReport? result;
  final ScanCaptureSchema schema;
  late final Set<Type> allowed;

  // A read may revoke demand but can never widen the original selection.
  void narrow(List<String> ids) {
    allowed.retainAll(
      ids
          .map(schema.interest)
          .whereType<TelemetryRecordType>()
          .map((type) => type.type),
    );
    reporter.restrict_to(allowed);
  }

  void close() {
    if (_closed) return;
    _closed = true;
    collector.dispose().ignore();
    events.dispose();
  }
}
