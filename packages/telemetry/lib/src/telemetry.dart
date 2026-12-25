import 'dart:async';
import 'dart:collection';
import 'dart:developer' as developer;

import 'package:rudra_events/rudra_events.dart';
import 'package:uuid/uuid.dart';

import 'capture_storage.dart';
import 'report.dart';

part 'live_observation.dart';
part 'registration.dart';
part 'reporter.dart';

/// Borrowed record observation capability. Each listener owns its subscription.
abstract interface class TelemetryObservation {
  /// Returns a fresh, bounded stream of future records assignable to [T].
  Stream<T> observe<T extends TelemetryRecord>();
}

/// Demand-driven projections of a borrowed event source.
///
/// ```dart
/// final telemetry = Telemetry(events: events, registration: registration);
/// final reporter = telemetry.reporter();
/// events.publisher<int>().publish(1);
/// final report = reporter.report();
/// await telemetry.dispose();
/// ```
final class Telemetry implements TelemetryObservation {
  /// Freezes [registration], including optional [remote_types] without local
  /// mappers. [events] must outlive the collector. [observer_capacity] bounds
  /// each live mailbox. [on_failure] receives isolated extension failures.
  Telemetry({
    required EventRegistry events,
    required TelemetryRegistration registration,
    Iterable<TelemetryRecordType> remote_types = const [],
    this.observer_capacity = default_observer_capacity,
    void Function(Object, StackTrace)? on_failure,
  }) : _events = events,
       _on_failure = on_failure ?? _log {
    if (observer_capacity <= 0) throw ArgumentError.value(observer_capacity);
    _records = EventRegistry(on_failure: _diagnose);
    for (final mapper in registration._mappers.values) {
      final input = _inputs.putIfAbsent(mapper._input, mapper._create_input);
      input.add(mapper._bind(this, _output(mapper._type)));
    }
    for (final type in remote_types) {
      _output(type);
    }
  }

  /// Maximum pending records per listener by default.
  static const default_observer_capacity = 128;

  /// Maximum records retained in a default report.
  static const default_report_capacity = 1024;

  /// Configured mailbox capacity.
  final int observer_capacity;

  final EventRegistry _events;
  late final EventRegistry _records;
  final void Function(Object, StackTrace) _on_failure;
  final _inputs = <Type, _Input>{};
  final _outputs = <Type, _Output>{};
  final _reporters = <TelemetryReporter>{};
  final _listeners = <_LiveObservation>{};
  bool _closed = false;
  bool _diagnosing = false;

  _Output _output(TelemetryRecordType type) =>
      _outputs.putIfAbsent(type.type, () => type._resolve(_records));

  void _refresh() {
    if (_closed) return;
    for (final input in _inputs.values) {
      input.refresh(_events);
    }
  }

  /// True when at least one mapped or transported record has a destination.
  bool get is_observed => _outputs.values.any((output) => output.active);

  /// Whether a transport should request the exact declared [type].
  bool wants_type(TelemetryRecordType type) =>
      _outputs[type.type]?.active ?? false;

  /// Delivers an authenticated immutable wire [record] at local receipt time.
  /// [execution_id] is descriptive and never grants access.
  void receive(TelemetryRecord record, {required String execution_id}) {
    if (_closed) return;
    final output = _outputs[record.runtimeType];
    if (output == null) {
      observation_failure(TelemetryFailure.representation);
      return;
    }
    output.send(record, execution_id: execution_id);
  }

  /// Returns a single-subscription stream with no replay. Overflow detaches
  /// that listener and ends its stream with [TelemetryOverflow].
  @override
  Stream<T> observe<T extends TelemetryRecord>() {
    _require_open();
    return _LiveObservation<T>(this).stream;
  }

  /// Opens a passive window now. [capacity] bounds retained references, and
  /// [types] optionally limits the default general capture. [storage] must
  /// synchronously seal its bounded view. Use a separate flush for disk I/O.
  TelemetryReporter reporter({
    int capacity = default_report_capacity,
    TelemetryStorageFactory? storage,
    Iterable<TelemetryRecordType>? types,
  }) {
    _require_open();
    if (capacity < 0) throw ArgumentError.value(capacity, 'capacity');
    final reporter = TelemetryReporter._(this, capacity, storage, types);
    _reporters.add(reporter);
    _refresh();
    return reporter;
  }

  /// Signals transport [failure] only to destinations interested in [types].
  void observation_failure(
    TelemetryFailure failure, {
    Iterable<TelemetryRecordType>? types,
  }) {
    if (types == null) {
      _loss(failure, null);
    } else {
      for (final type in types) {
        _loss(failure, type);
      }
    }
  }

  /// Marks open captures receiving a partial batch of [types] with [failure].
  /// Live listeners may still consume its prefix before their error signal.
  void mark_reports(
    TelemetryFailure failure, {
    required Iterable<TelemetryRecordType> types,
  }) {
    for (final reporter in _reporters) {
      if (types.any(reporter._includes)) reporter._failures.add(failure);
    }
  }

  void _loss(TelemetryFailure failure, TelemetryRecordType? type) {
    for (final reporter in _reporters) {
      if (type == null || reporter._includes(type))
        reporter._failures.add(failure);
    }
    for (final listener in _listeners.toList()) {
      if (type == null || listener.accepts(type)) listener.fail(failure);
    }
  }

  void _diagnose(Object error, StackTrace stack) {
    if (_diagnosing) return;
    _diagnosing = true;
    try {
      _on_failure(error, stack);
    } catch (_) {
      // The diagnostic sink cannot influence domain execution.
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

  /// Detaches all input subscriptions and cancels open windows. Paused
  /// listeners cannot delay disposal. The borrowed registry remains open.
  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    for (final input in _inputs.values) {
      input.detach();
    }
    for (final reporter in _reporters.toList()) {
      reporter.cancel();
    }
    for (final listener in _listeners.toList()) {
      listener.close();
    }
    _records.dispose();
  }

  void _require_open() {
    if (_closed) throw StateError('Telemetry is closed.');
  }
}
