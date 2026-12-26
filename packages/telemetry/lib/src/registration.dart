part of 'telemetry.dart';

/// Immutable observation. Snapshot mutable input and bound each record's size.
abstract interface class TelemetryRecord {}

/// Reifies a record type for selective live observation and transport binding.
final class TelemetryRecordType<T extends TelemetryRecord> {
  /// Describes records assignable to [T], including subtypes.
  const TelemetryRecordType();

  /// Whether this type includes every value of [other].
  bool includes(TelemetryRecordType other) => other is TelemetryRecordType<T>;

  /// Exact declared output.
  Type get type => T;

  _Output<T> _resolve() => _Output<T>();
}

/// A feature-owned, synchronous mapping of exact input [T] to records of [R].
///
/// ```dart
/// registration.add(TelemetryMapper<int, Count>('example.count',
///   (value) => [Count(value)]));
/// ```
final class TelemetryMapper<T extends Object, R extends TelemetryRecord> {
  /// Binds unique [id] to [map]. Yield zero or more immutable records in order.
  TelemetryMapper(this.id, this.map);

  /// Stable, feature-qualified identity.
  final String id;

  /// Maps one model synchronously. Iteration errors signal collection loss.
  final Iterable<R> Function(T) map;

  // Keep the reified bindings on the mapper even if the caller widened it.
  TelemetryRecordType<R> get _type => TelemetryRecordType<R>();
  Type get _input => T;

  _Input<T> _create_input() => _Input<T>();

  _Mapping<T> _bind(Telemetry owner, _Output output) {
    return _Mapping<T>(output, (value, audience) {
      try {
        for (final record in map(value)) {
          if (!audience.active) break;
          audience.send<R>(record);
        }
      } catch (error, stack) {
        audience.fail(TelemetryFailure.mapping);
        owner._diagnose(StateError('Mapper $id failed: $error'), stack);
      }
    });
  }
}

/// Explicit mapper composition. Each runtime freezes its own registration order.
final class TelemetryRegistration {
  final _mappers = <String, TelemetryMapper<Object, TelemetryRecord>>{};

  /// Copies the current bindings so later additions remain local to the builder.
  TelemetryRegistration snapshot() =>
      TelemetryRegistration().._mappers.addAll(_mappers);

  /// Adds [mapper]. A blank or duplicate identity fails during composition.
  void add<T extends Object, R extends TelemetryRecord>(
    TelemetryMapper<T, R> mapper,
  ) {
    if (mapper.id.trim().isEmpty) throw ArgumentError.value(mapper.id, 'id');
    if (_mappers.containsKey(mapper.id)) {
      throw StateError('Duplicate telemetry mapper: ${mapper.id}');
    }
    _mappers[mapper.id] = mapper;
  }
}

final class _Mapping<T> {
  _Mapping(this.output, this.apply);
  final _Output output;
  final void Function(T, _Audience) apply;
}

/// Freeze recipients at registration change, never at delayed mapping time.
/// All generations share one FIFO, including while older handles retire.
final class _Input<T extends Object> {
  final _all = <_Mapping<T>>[];
  EventSubscription? _subscription;

  void add(_Mapping mapping) => _all.add(mapping as _Mapping<T>);

  void refresh(Telemetry owner) {
    detach();
    final selected = [
      for (final mapper in _all)
        if (mapper.output.active) (mapper, mapper.output.audience),
    ];
    if (selected.isEmpty || owner._events.is_retired) return;
    _subscription = owner._events.subscribe<T>(
      (value) {
        for (final (mapper, audience) in selected) {
          if (audience.active) mapper.apply(value, audience);
        }
      },
      sequence: owner._sequence,
      on_loss: (_) {
        for (final (_, audience) in selected) {
          audience.fail(TelemetryFailure.delivery);
        }
      },
    );
  }

  void detach() {
    _subscription?.cancel();
    _subscription = null;
  }
}

/// Preserves the declared output type even for widened wire records.
final class _Output<R extends TelemetryRecord> {
  final type = TelemetryRecordType<R>();
  _Audience audience = const _Audience([], []);
  bool get active => audience.active;

  void refresh(Telemetry owner) {
    audience = _Audience(
      [
        for (final reporter in owner._reporters)
          if (reporter._includes(type)) reporter,
      ],
      [
        for (final listener in owner._listeners)
          if (listener.accepts(type)) listener,
      ],
    );
  }

  void receive(Telemetry owner, R record, String execution_id) {
    final current = audience;
    if (!current.active) return;
    owner._schedule(
      () => current.send<R>(record, execution_id: execution_id),
      current,
    );
  }
}

/// Overlapping reports share a single immutable entry. A closed window
/// remains eligible for its accepted prefix until the seal marker runs.
final class _Audience {
  const _Audience(this.reports, this.listeners);
  final List<TelemetryReporter> reports;
  final List<_LiveObservation> listeners;

  bool get active =>
      reports.any((r) => !r._saturated) || listeners.any((l) => !l.ended);

  void send<R extends TelemetryRecord>(R record, {String? execution_id}) {
    if (reports.isNotEmpty) {
      final entry = TelemetryEntry<R>(record, execution_id: execution_id);
      for (final reporter in reports) {
        if (!reporter._saturated) reporter._append(entry);
      }
    }
    for (final listener in listeners) {
      if (!listener.ended) listener.add(record);
    }
  }

  void fail(TelemetryFailure failure) {
    for (final reporter in reports) {
      reporter._failures.add(failure);
    }
    for (final listener in listeners) {
      listener.fail(failure);
    }
  }
}
