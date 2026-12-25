/// An immutable record of an observation. Implementations must snapshot any
/// mutable input and retain only deeply immutable values of bounded size.
abstract interface class TelemetryRecord {}

/// Reified record type for declaring interest without reflection.
final class TelemetryRecordType<T extends TelemetryRecord> {
  /// Describes records assignable to [T], including subtypes.
  const TelemetryRecordType();

  /// Whether this type includes [record].
  bool accepts(TelemetryRecord record) => record is T;

  /// Whether this type includes every value of [other].
  bool includes(TelemetryRecordType other) => other is TelemetryRecordType<T>;
}

/// Borrowed producer capability. No retention is implied by recording.
abstract interface class TelemetryRecorder {
  /// Maps [model] using the registrations applicable to its actual value.
  void record<T extends Object>(T model);
}

/// A feature-owned, typed mapping. The generic binding lives on this object,
/// so widening a mapper or model reference cannot change input resolution.
final class TelemetryMapper<T extends Object, R extends TelemetryRecord> {
  /// Registers a stable, feature-qualified [id] and synchronous [map].
  /// Each iteration must finish and yield immutable records in source order.
  /// Set [exact_output] when every result has the exact runtime type [R].
  /// This lets dispatch skip the mapper for unrelated typed subscriptions.
  TelemetryMapper(this.id, this.map, {this.exact_output = false});

  /// Whether output is restricted to the exact declared type.
  final bool exact_output;
  final _output = TelemetryRecordType<R>();

  /// Unique composition identity, independent of input and output types.
  final String id;

  /// Translates one input into zero or more independent records.
  final Iterable<R> Function(T) map;

  void _dispatch(
    Object value,
    void Function(TelemetryRecord) deliver,
    bool Function(TelemetryRecordType?) interested,
  ) {
    final output = exact_output ? _output : null;
    if (value is T && interested(output)) {
      for (final record in map(value)) {
        if (exact_output && record.runtimeType != R) {
          throw StateError('Mapper $id declared an exact output of $R.');
        }
        deliver(record);
        if (!interested(output)) break;
      }
    }
  }
}

/// Explicit mapper composition. Each runtime takes an immutable snapshot.
///
/// A mapper for a base class matches its subclasses, including when a caller
/// records through Object. Unregistered inputs are ignored. Multiple mappers
/// for the same type run in insertion order. Each mapper failure is isolated.
final class TelemetryRegistration {
  final _mappers = <String, TelemetryMapper<Object, TelemetryRecord>>{};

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

  /// Freezes the current dispatch order and type bindings for one runtime.
  /// [on_failure] receives a failed mapper identity and the underlying error.
  void Function(Object, void Function(TelemetryRecord)) bind(
    void Function(String, Object, StackTrace) on_failure,
    bool Function(TelemetryRecordType?) interested,
  ) {
    final ordered = List<TelemetryMapper<Object, TelemetryRecord>>.unmodifiable(
      _mappers.values,
    );
    return (model, deliver) {
      for (final mapper in ordered) {
        try {
          mapper._dispatch(model, deliver, interested);
        } catch (error, stack) {
          on_failure(mapper.id, error, stack);
        }
      }
    };
  }
}
