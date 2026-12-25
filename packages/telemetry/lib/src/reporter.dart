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
    for (final output in _owner._outputs.values) {
      if (_includes(output.type))
        _subscriptions[output.type.type] = output.capture(_append);
    }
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
  final _subscriptions = <Type, EventSubscription>{};
  final List<TelemetryRecordType>? _types;
  int _stored = 0;
  TelemetryReport? _report;
  bool _sealing = false;

  bool _includes(TelemetryRecordType type) =>
      _types?.any((accepted) => accepted.includes(type)) ?? true;

  /// Permanently removes future demand outside [types]. Existing records
  /// remain part of the window. Used by transports when listeners detach.
  void restrict_to(Set<Type> types) {
    if (_sealing) return;
    for (final type in _subscriptions.keys.toList()) {
      if (!types.contains(type)) _subscriptions.remove(type)!.cancel();
    }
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
    _detach();
  }

  void _detach() {
    for (final subscription in _subscriptions.values) {
      subscription.cancel();
    }
    _subscriptions.clear();
    _owner._refresh();
  }

  /// Closes admission immediately and returns the same immutable report on
  /// every call. An operation still in progress is not a collection failure.
  TelemetryReport report() {
    if (_report case final existing?) return existing;
    if (_sealing) throw StateError('Recursive storage finalization.');
    _sealing = true;
    _clock.stop();
    final ended_at = DateTime.now().toUtc();
    _owner._reporters.remove(this);
    _detach();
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
    return _report = TelemetryReport(
      id: id,
      started_at: _started_at,
      ended_at: ended_at,
      elapsed: _clock.elapsed,
      entries: entries,
      failures: _failures,
    );
  }

  /// Seals a partial report without cancelling domain execution.
  TelemetryReport cancel() {
    if (!_sealing) _failures.add(TelemetryFailure.cancelled);
    return report();
  }
}
