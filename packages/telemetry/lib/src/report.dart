import 'telemetry.dart';

/// Finite failure categories retained once each, even under sustained loss.
enum TelemetryFailure {
  /// At least one record exceeded the retained prefix.
  capacity,

  /// The retention adapter failed during admission or finalization.
  storage,

  /// A mapper threw before finishing its input.
  mapping,

  /// The operation or capture owner cancelled collection.
  cancelled,

  /// The authoritative batch could not be collected from its session.
  transport,

  /// A mapped record lacked a supported transport representation.
  representation,

  /// Event admission failed or a pending delivery was forcibly discarded.
  delivery,
}

/// Immutable record and optional producer execution identity at delivery.
final class TelemetryEntry<R extends TelemetryRecord> {
  /// Associates [record] with the explicitly bound [execution_id].
  const TelemetryEntry(this.record, {this.execution_id});

  /// Declared output channel, retained even after widening the entry.
  Type get record_type => R;

  /// Mapped immutable fact.
  final R record;

  /// Execution identity supplied by its owner, such as a host scan ID.
  final String? execution_id;
}

/// An immutable, ordered collection and lifecycle evidence for one capture.
final class TelemetryReport {
  /// Copies [entries] and [failures]. [elapsed] comes from a monotonic clock.
  TelemetryReport({
    required this.id,
    required this.started_at,
    required this.ended_at,
    required this.elapsed,
    required Iterable<TelemetryEntry> entries,
    required Iterable<TelemetryFailure> failures,
  }) : entries = List.unmodifiable(entries),
       failures = Set.unmodifiable(failures);

  /// Unique capture identity, independent of access authority.
  final String id;

  /// UTC capture creation time.
  final DateTime started_at;

  /// UTC end of admission, excluding the subsequent drain.
  final DateTime ended_at;

  /// Monotonic time from creation to the admission cut.
  final Duration elapsed;

  /// Records in local delivery order.
  final List<TelemetryEntry> entries;

  /// All categories observed before sealing.
  final Set<TelemetryFailure> failures;

  /// Whether this capture finalized without loss, cancellation or failure.
  bool get is_complete => failures.isEmpty;

  /// Selects records assignable to [T], retaining their relative order.
  /// Supply [execution_id] to select a single producer execution.
  Iterable<T> records<T extends TelemetryRecord>({String? execution_id}) =>
      entries
          .where(
            (entry) =>
                execution_id == null || entry.execution_id == execution_id,
          )
          .map((entry) => entry.record)
          .whereType<T>();
}
