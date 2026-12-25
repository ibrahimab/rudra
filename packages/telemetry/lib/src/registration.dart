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

  _Output<T> _resolve(EventRegistry records) => _Output<T>(records);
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
    final destination = output as _Output<R>;
    return _Mapping<T>(destination, (value) {
      try {
        for (final record in map(value)) {
          if (!destination.active) break;
          destination.send(record);
        }
      } catch (error, stack) {
        owner._loss(TelemetryFailure.mapping, destination.type);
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
  final void Function(T) apply;
}

/// Resolve the ordered set of relevant projections only when demand changes.
final class _Input<T extends Object> {
  final _all = <_Mapping<T>>[];
  List<_Mapping<T>> _active = const [];
  EventSubscription? _subscription;

  void add(_Mapping mapping) => _all.add(mapping as _Mapping<T>);

  void refresh(EventRegistry source) {
    _active = [
      for (final mapper in _all)
        if (mapper.output.active) mapper,
    ];
    if (_active.isEmpty) {
      detach();
    } else {
      _subscription ??= source.subscribe<T>(_consume);
    }
  }

  void _consume(T value) {
    for (final mapper in _active) {
      if (mapper.output.active) mapper.apply(value);
    }
  }

  void detach() {
    _subscription?.cancel();
    _subscription = null;
  }
}

/// Live delivery needs no capture envelope. Concurrent reports share an entry.
final class _Output<R extends TelemetryRecord> {
  _Output(this._registry)
    : _live = _registry.publisher<R>(),
      _captures = _registry.publisher<TelemetryEntry<R>>();

  final EventRegistry _registry;
  final EventPublisher<R> _live;
  final EventPublisher<TelemetryEntry<R>> _captures;
  final type = TelemetryRecordType<R>();

  bool get active => _live.has_subscribers || _captures.has_subscribers;

  EventSubscription listen(void Function(TelemetryRecord) receive) =>
      _registry.subscribe<R>(receive);

  EventSubscription capture(void Function(TelemetryEntry) receive) =>
      _registry.subscribe<TelemetryEntry<R>>(receive);

  void send(R record, {String? execution_id}) {
    if (_captures.has_subscribers) {
      _captures.publish(TelemetryEntry<R>(record, execution_id: execution_id));
    }
    _live.publish(record);
  }
}
