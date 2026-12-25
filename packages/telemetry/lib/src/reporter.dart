part of 'telemetry.dart';

/// Tracks related local runs and their explicitly admitted continuations.
///
/// Nested reporters capture exclusively in their innermost scope. Independent
/// overlapping runs never share a mutable current-reporter slot. Concurrent
/// runs on the same reporter intentionally contribute to one ordered report.
final class TelemetryReporter {
  TelemetryReporter._(
    this._owner,
    this.capacity,
    TelemetryStorageFactory? storage,
    Iterable<TelemetryRecordType>? types,
  ) : _types = types == null ? null : List.unmodifiable(types) {
    _storage =
        storage?.call(id, _started_at, capacity) ??
        MemoryTelemetryStorage(capacity);
    _subscription = _owner._records.on<TelemetryRecord>((record) {
      if (!identical(_owner._current, this)) return;
      if (!_wants_more) return;
      final types = _types;
      if (types != null && !types.any((type) => type.accepts(record))) return;
      try {
        if (!_storage.try_append(
          TelemetryEntry(record, execution_id: _owner._execution_id),
        )) {
          _wants_more = false;
          _failures.add(TelemetryFailure.capacity);
        } else {
          _stored_count++;
        }
      } catch (error, stack) {
        _wants_more = false;
        _failures.add(TelemetryFailure.storage);
        _owner._diagnose(error, stack);
      }
    });
  }

  /// Unique local identity. Transport must separately authorize access.
  final String id = const Uuid().v4();

  /// Upper bound on retained record references.
  final int capacity;
  final Telemetry _owner;
  final _started_at = DateTime.now().toUtc();
  final _clock = Stopwatch()..start();
  late final TelemetryCaptureStorage _storage;
  final _failures = <TelemetryFailure>{};
  final _sealed = Completer<TelemetryReport>();
  late final EventHook _subscription;
  int _admitted = 0;
  int _stored_count = 0;
  bool _finishing = false;

  bool _sealing = false;
  bool _wants_more = true;
  final List<TelemetryRecordType>? _types;

  bool _includes(TelemetryRecordType type) {
    final types = _types;
    return types == null || types.any((accepted) => accepted.includes(type));
  }

  /// Runs [operation] in this reporter's zone and returns its result.
  /// An exception marks the report and propagates with its original stack.
  /// Calling this after finalization starts throws [StateError].
  Future<T> run<T>(FutureOr<T> Function() operation) {
    if (_finishing) throw StateError('Capture is finalizing.');
    return _run(operation);
  }

  Future<T> _run<T>(FutureOr<T> Function() operation) async {
    _admitted++;
    final extent = _CaptureExtent(this, _owner._extent);
    try {
      return await runZoned(
        () => Future.sync(operation),
        zoneValues: {_owner._zone_key: extent},
      );
    } catch (_) {
      if (!_sealing) _failures.add(TelemetryFailure.operation);
      rethrow;
    } finally {
      // Detached timers must lose correlation when their admitted work ends.
      extent.reporter = null;
      extent.parent = null;
      _admitted--;
      if (_finishing && _admitted == 0) _seal();
    }
  }

  /// Stops new root runs and drains already admitted work. Repeated calls
  /// return the same future and report. Await outside this reporter's run.
  Future<TelemetryReport> report() {
    if (_owner._extent?.includes(this) ?? false) {
      throw StateError('A capture cannot await its own completion.');
    }
    _finishing = true;
    if (_admitted == 0) _seal();
    return _sealed.future;
  }

  /// Revokes all admissions immediately and returns an immutable partial
  /// report. It does not cancel the underlying domain operation. Repeated
  /// cancellation or reporting returns the previously sealed result.
  Future<TelemetryReport> cancel() {
    if (!_sealing) {
      _failures.add(TelemetryFailure.cancelled);
      _finishing = true;
      _seal();
    }
    return _sealed.future;
  }

  void _seal() {
    if (_sealing) return;
    _sealing = true;
    _subscription.cancel();
    _clock.stop();
    _sealed.complete(_finish_storage());
  }

  Future<TelemetryReport> _finish_storage() async {
    final ended_at = DateTime.now().toUtc();
    List<TelemetryEntry> entries = const [];
    try {
      entries = await _storage.finish(
        ended_at: ended_at,
        elapsed: _clock.elapsed,
        failures: Set.unmodifiable(_failures),
      );
      if (entries.length != _stored_count) {
        _failures.add(TelemetryFailure.storage);
      }
      if (entries.length > capacity) {
        _failures.add(TelemetryFailure.capacity);
        entries = entries.sublist(0, capacity);
      }
    } catch (error, stack) {
      _failures.add(TelemetryFailure.storage);
      _owner._diagnose(error, stack);
    } finally {
      _owner._reporters.remove(this);
    }
    return TelemetryReport(
      id: id,
      started_at: _started_at,
      ended_at: ended_at,
      elapsed: _clock.elapsed,
      entries: entries,
      failures: _failures,
    );
  }
}

final class _CaptureExtent {
  _CaptureExtent(this.reporter, this.parent);
  _CaptureExtent? parent;

  // A nested run must not wait for an enclosing run that is awaiting it.
  bool includes(TelemetryReporter candidate) {
    for (
      _CaptureExtent? extent = this;
      extent != null;
      extent = extent.parent
    ) {
      if (identical(extent.active_reporter, candidate)) return true;
    }
    return false;
  }

  TelemetryReporter? reporter;
  TelemetryReporter? get active_reporter =>
      (reporter?._sealing ?? true) ? null : reporter;
}
