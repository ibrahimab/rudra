import 'dart:async';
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
  /// Returns a fresh, ordered stream of future records assignable to [T].
  Stream<T> observe<T extends TelemetryRecord>();
}

/// Demand-driven projections of a borrowed event source.
///
/// ```dart
/// final telemetry = Telemetry(events: events, registration: registration);
/// final reporter = telemetry.reporter();
/// events.publisher<int>().publish(1);
/// final report = await reporter.report();
/// await telemetry.dispose();
/// ```
final class Telemetry implements TelemetryObservation {
  /// Freezes [registration], including optional [remote_types] without local
  /// mappers. [events] must outlive the collector. [on_failure] receives isolated extension failures.
  Telemetry({
    required EventRegistry events,
    required TelemetryRegistration registration,
    Iterable<TelemetryRecordType> remote_types = const [],
    FutureOr<void> Function(Object, StackTrace)? on_failure,
  }) : _events = events,
       _on_failure = on_failure ?? _log {
    for (final mapper in registration._mappers.values) {
      final input = _inputs.putIfAbsent(mapper._input, mapper._create_input);
      input.add(mapper._bind(this, _output(mapper._type)));
    }
    for (final type in remote_types) {
      _output(type);
    }
  }

  /// Maximum records retained in a default report.
  static const default_report_capacity = 1024;

  final EventRegistry _events;
  final _sequence = EventSequence();
  Future<void>? _closing;
  final FutureOr<void> Function(Object, StackTrace) _on_failure;
  final _inputs = <Type, _Input>{};
  final _outputs = <Type, _Output>{};
  final _reporters = <TelemetryReporter>{};
  final _listeners = <_LiveObservation>{};
  bool _closed = false;
  bool _diagnosing = false;

  _Output _output(TelemetryRecordType type) =>
      _outputs.putIfAbsent(type.type, type._resolve);

  void _refresh() {
    if (_closed) return;
    for (final output in _outputs.values) {
      output.refresh(this);
    }
    for (final input in _inputs.values) {
      input.refresh(this);
    }
  }

  /// True when at least one mapped or transported record has a destination.
  bool get is_observed =>
      !_closed && _outputs.values.any((output) => output.active);

  /// Whether a transport should request the exact declared [type].
  bool wants_type(TelemetryRecordType type) =>
      !_closed && (_outputs[type.type]?.active ?? false);

  /// Delivers an authenticated immutable wire [record] at local receipt time.
  /// [execution_id] is descriptive and never grants access.
  void receive(TelemetryRecord record, {required String execution_id}) {
    if (_closed) return;
    final output = _outputs[record.runtimeType];
    if (output == null) {
      observation_failure(TelemetryFailure.representation);
      return;
    }
    output.receive(this, record, execution_id);
  }

  /// Returns a single-subscription stream with no replay or lag cutoff.
  /// Use await-for or asyncMap for sequential asynchronous processing.
  /// A paused subscription retains its prefix until resumed or cancelled.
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

  /// Waits for accepted mapping and storage, excluding stream callbacks.
  Future<void> drain() => _sequence.drain();

  /// Signals transport [failure] to current recipients of [types], after
  /// already accepted records. Omitting [types] selects all destinations.
  void observation_failure(
    TelemetryFailure failure, {
    Iterable<TelemetryRecordType>? types,
  }) {
    if (_closed) return;
    if (types == null) {
      final all = _Audience(_reporters.toList(), _listeners.toList());
      _schedule(() => all.fail(failure), all);
      return;
    }
    final selected = types.map((t) => t.type).toSet();
    for (final output in _outputs.values) {
      if (!selected.contains(output.type.type)) continue;
      final audience = output.audience;
      if (audience.active) _schedule(() => audience.fail(failure), audience);
    }
  }

  /// Marks open windows affected by [failure] for [types] without ending
  /// live delivery. Use when an incomplete transport prefix is still arriving.
  void mark_reports(
    TelemetryFailure failure, {
    required Iterable<TelemetryRecordType> types,
  }) {
    for (final reporter in _reporters) {
      if (types.any(reporter._includes)) reporter._failures.add(failure);
    }
  }

  void _schedule(void Function() action, _Audience audience) {
    void rejected(Object error, StackTrace stack) {
      audience.fail(TelemetryFailure.delivery);
      _diagnose(error, stack);
    }

    try {
      _sequence.schedule(action).catchError(rejected);
    } catch (error, stack) {
      rejected(error, stack);
    }
  }

  void _diagnose(Object error, StackTrace stack) {
    if (_diagnosing) return;
    _diagnosing = true;
    try {
      final result = _on_failure(error, stack);
      if (result is Future<void>) result.ignore();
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
  Future<void> dispose() => _closing ??= _dispose();

  Future<void> _dispose() async {
    _closed = true;
    for (final input in _inputs.values) {
      input.detach();
    }
    await Future.wait([
      for (final reporter in _reporters.toList()) reporter.cancel(),
    ]);
    await drain();
    for (final listener in _listeners.toList()) {
      listener.close();
    }
    _outputs.clear();
    _inputs.clear();
  }

  void _require_open() {
    if (_closed) throw StateError('Telemetry is closed.');
  }
}
