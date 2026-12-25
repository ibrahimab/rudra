import 'dart:async';
import 'dart:collection';
import 'dart:developer' as developer;

import 'package:uuid/uuid.dart';

import 'event_hooks.dart';
import 'capture_storage.dart';
import 'registration.dart';
import 'report.dart';

part 'live_observation.dart';
part 'reporter.dart';

/// Borrowed record observation capability. Each listener owns its subscription.
abstract interface class TelemetryObservation {
  /// Returns a fresh, bounded stream of future records assignable to [T].
  Stream<T> observe<T extends TelemetryRecord>();
}

/// Owns typed dispatch, scoped reporters and independent live subscriptions.
///
/// Example:
/// ```dart
/// final telemetry = Telemetry(registration: registration);
/// final reporter = telemetry.reporter();
/// await reporter.run(() => telemetry.record(model));
/// final report = await reporter.report();
/// await telemetry.dispose();
/// ```
final class Telemetry implements TelemetryRecorder, TelemetryObservation {
  /// Snapshots [registration]. [observer_capacity] bounds each live mailbox.
  /// [on_failure] optionally receives isolated mapping and hook diagnostics.
  Telemetry({
    required TelemetryRegistration registration,
    this.observer_capacity = default_observer_capacity,
    void Function(Object, StackTrace)? on_failure,
  }) : _on_failure = on_failure ?? _log {
    if (observer_capacity <= 0) throw ArgumentError.value(observer_capacity);
    _records = EventHooks(on_failure: diagnose_hook);
    _map = registration.bind((id, error, stack) {
      note_failure(TelemetryFailure.mapping);
      _diagnose(StateError('Telemetry mapper $id failed: $error'), stack);
    }, _wants_output);
  }

  /// Maximum pending records per listener by default.
  static const default_observer_capacity = 128;

  /// Maximum records retained in a default report.
  static const default_report_capacity = 1024;

  /// Configured mailbox capacity.
  final int observer_capacity;

  final void Function(Object, StackTrace) _on_failure;
  late final EventHooks<TelemetryRecord> _records;
  late final void Function(Object, void Function(TelemetryRecord)) _map;
  final _reporters = <TelemetryReporter>{};
  final _listeners = <_LiveObservation>{};
  bool _closed = false;
  bool _mapping = false;
  bool _diagnosing = false;

  // A distinct zone key per runtime keeps borrowed SDKs independent.
  final _zone_key = Object();
  final _execution_key = Object();

  /// Binds [execution_id] to publications during [operation] in this isolate.
  /// This identity is descriptive and confers no authority or admission.
  T with_execution<T>(String execution_id, T Function() operation) =>
      runZoned(operation, zoneValues: {_execution_key: execution_id});

  String? get _execution_id => Zone.current[_execution_key] as String?;

  _CaptureExtent? get _extent => Zone.current[_zone_key] as _CaptureExtent?;
  TelemetryReporter? get _current => _extent?.active_reporter;

  /// ID of the innermost active run in this runtime, or null outside it.
  String? get capture_id => _current?.id;

  /// Immutable type selection of the active capture. Null means unrestricted
  /// capture when [capture_id] is present, or absence of a local scope.
  List<TelemetryRecordType>? get capture_types => _current?._types;

  /// Whether this execution has a scoped capture or any live subscribers.
  bool get is_observed => _current != null || _listeners.isNotEmpty;

  bool _wants_output(TelemetryRecordType? type) => type == null
      ? _listeners.isNotEmpty || (_current?._wants_more ?? false)
      : wants_type(type);

  /// Whether this execution has demand for an exact mapped [type].
  bool wants_type(TelemetryRecordType type) {
    final current = _current;
    if (current != null && current._wants_more && current._includes(type))
      return true;
    for (final listener in _listeners) {
      if (listener.accepts(type)) return true;
    }
    return false;
  }

  /// Maps [model] synchronously when at least one destination can use it.
  /// A failed mapper leaves earlier records admitted and later mappers run.
  @override
  void record<T extends Object>(T model) {
    if (_closed || (_listeners.isEmpty && !(_current?._wants_more ?? false))) {
      return;
    }
    if (_mapping) {
      diagnose_hook(
        StateError('Recursive telemetry mapping.'),
        StackTrace.current,
      );
      return;
    }
    _mapping = true;
    try {
      _map(model, _deliver);
    } finally {
      _mapping = false;
    }
  }

  late final void Function(TelemetryRecord) _deliver = _records.publish;

  /// Delivers an already immutable [record] from a correlated transport
  /// adapter through the same dispatch used by local mappings.
  void receive(TelemetryRecord record) => _records.publish(record);

  /// Returns a single-subscription stream with no replay. Overflow detaches
  /// that listener and ends its stream with [TelemetryOverflow].
  @override
  Stream<T> observe<T extends TelemetryRecord>() {
    _require_open();
    return _LiveObservation<T>(this).stream;
  }

  /// Opens a uniquely identified capture with space for [capacity] records.
  /// Zero permits lifecycle-only capture and flags the first omitted record.
  /// [types] optionally limits retention to matching record types.
  /// Supply [storage] to own retention and flush through a custom adapter.
  TelemetryReporter reporter({
    int capacity = default_report_capacity,
    TelemetryStorageFactory? storage,
    Iterable<TelemetryRecordType>? types,
  }) {
    _require_open();
    if (capacity < 0) throw ArgumentError.value(capacity, 'capacity');
    final reporter = TelemetryReporter._(this, capacity, storage, types);
    _reporters.add(reporter);
    return reporter;
  }

  /// Admits [work] to the current scope before invoking it. A reporter waits
  /// for this future even when the operation's public API returns at admission.
  /// Outside a scope this returns the normal operation future.
  Future<T> follow<T>(FutureOr<T> Function() work) {
    final reporter = _current;
    return reporter == null ? Future.sync(work) : reporter._run(work);
  }

  /// Marks the current scope with [failure]. Live listeners receive remote
  /// collection failures through [observation_failure].
  void note_failure(TelemetryFailure failure) =>
      _current?._failures.add(failure);

  /// Delivers a collection error to live observers and marks the active scope.
  void observation_failure(TelemetryFailure failure) {
    note_failure(failure);
    for (final listener in _listeners.toList()) {
      listener.fail(failure);
    }
  }

  /// Reports [error] and [stack] without throwing back into a domain producer.
  void diagnose_hook(Object error, StackTrace stack) {
    note_failure(TelemetryFailure.hook);
    _diagnose(error, stack);
  }

  void _diagnose(Object error, StackTrace stack) {
    if (_diagnosing) return;
    _diagnosing = true;
    try {
      _on_failure(error, stack);
    } catch (_) {
      // A diagnostic callback has no authority over the observed operation.
    } finally {
      _diagnosing = false;
    }
  }

  static void _log(Object error, StackTrace stack) => developer.log(
    'Telemetry delivery failed.',
    name: 'rudra.telemetry',
    error: error,
    stackTrace: stack,
  );

  /// Cancels unsealed captures and closes live subscriptions. Borrowed late
  /// publications are ignored. Paused listeners cannot delay disposal.
  Future<void> dispose() => _disposal ??= _dispose();
  Future<void>? _disposal;
  Future<void> _dispose() async {
    _closed = true;
    final closing = [
      for (final reporter in _reporters.toList()) reporter.cancel(),
    ];
    for (final listener in _listeners.toList()) {
      listener.close();
    }
    _records.dispose();
    await Future.wait(closing);
  }

  void _require_open() {
    if (_closed) throw StateError('Telemetry is closed.');
  }
}
