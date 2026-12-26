part of 'telemetry.dart';

/// A passive local receipt window. Windows overlap independently. Neither
/// closing nor cancelling a window waits for or changes application work.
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
    _types_allowed = {
      for (final output in _owner._outputs.values)
        if (_types?.any((type) => type.includes(output.type)) ?? true)
          output.type.type,
    };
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
  late final Set<Type> _types_allowed;
  final List<TelemetryRecordType>? _types;
  int _stored = 0;
  Future<TelemetryReport>? _report;
  bool _saturated = false;
  bool _sealing = false;

  bool _includes(TelemetryRecordType type) =>
      !_saturated && _types_allowed.contains(type.type);

  /// Permanently removes future demand outside [types]. Existing records
  /// remain part of the window. Used by transports when listeners detach.
  void restrict_to(Set<Type> types) {
    if (_sealing) return;
    _types_allowed.retainAll(types);
    _owner._refresh();
  }

  void _append(TelemetryEntry entry) {
    try {
      if (_stored < capacity && _storage.try_append(entry)) {
        _stored++;
        return;
      }
      _failures.add(TelemetryFailure.capacity);
    } catch (error, stack) {
      _failures.add(TelemetryFailure.storage);
      _owner._diagnose(error, stack);
    }
    // Stop input demand on the first omitted record, even on a long scan.
    _saturated = true;
    if (!_sealing) _owner._refresh();
  }

  /// Stops admission immediately. The same future on every call seals
  /// previously accepted inputs in order, independently of application work.
  Future<TelemetryReport> report() {
    if (_report case final existing?) return existing;
    _sealing = true;
    _clock.stop();
    final ended_at = DateTime.now().toUtc();
    _owner._reporters.remove(this);
    _owner._refresh();
    return _report = _seal(ended_at);
  }

  Future<TelemetryReport> _seal(DateTime ended_at) async {
    await _owner.drain();
    List<TelemetryEntry> entries = const [];
    try {
      final retained = _storage.finish(
        ended_at: ended_at,
        elapsed: _clock.elapsed,
        failures: Set.unmodifiable(_failures),
      );
      if (retained.length != _stored) _failures.add(TelemetryFailure.storage);
      entries = retained.take(_stored).toList(growable: false);
    } catch (error, stack) {
      _failures.add(TelemetryFailure.storage);
      _owner._diagnose(error, stack);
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

  /// Seals a partial report without cancelling domain execution.
  Future<TelemetryReport> cancel() {
    if (!_sealing) _failures.add(TelemetryFailure.cancelled);
    return report();
  }
}
