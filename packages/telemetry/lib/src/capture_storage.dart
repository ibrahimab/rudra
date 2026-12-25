import 'dart:async';

import 'report.dart';

/// Creates a new, exclusively owned store per capture. [id] and [started_at]
/// identify the capture. [capacity] bounds the report returned to its caller.
typedef TelemetryStorageFactory = TelemetryCaptureStorage Function(
  String id,
  DateTime started_at,
  int capacity,
);

/// Retention port for one capture. A future adapter may enqueue bounded
/// writes and flush them during [finish]. The producer never awaits storage.
abstract interface class TelemetryCaptureStorage {
  /// Admits immutable [entry] synchronously, in order. Return false on
  /// saturation. Never block or maintain an unbounded write queue.
  bool try_append(TelemetryEntry entry);

  /// Stops admission, drains admitted writes, releases resources and returns
  /// the bounded retained entries. [ended_at] and monotonic [elapsed] mark
  /// the end of collection. [failures] includes cancellation and prior loss.
  /// The reporter calls this once, even on cancellation. Adapters must
  /// release resources on error. A failed flush marks the report incomplete.
  FutureOr<List<TelemetryEntry>> finish({
    required DateTime ended_at,
    required Duration elapsed,
    required Set<TelemetryFailure> failures,
  });
}

/// Default append-only memory store. Uses at most [capacity] record slots.
final class MemoryTelemetryStorage implements TelemetryCaptureStorage {
  /// Creates an empty store with the nonnegative [capacity].
  MemoryTelemetryStorage(this.capacity) {
    if (capacity < 0) throw ArgumentError.value(capacity, 'capacity');
  }

  /// Record limit supplied by the reporter owner.
  final int capacity;
  List<TelemetryEntry>? _entries = [];

  @override
  bool try_append(TelemetryEntry entry) {
    final entries = _entries;
    if (entries == null) throw StateError('Storage is finalized.');
    if (entries.length >= capacity) return false;
    entries.add(entry);
    return true;
  }

  @override
  List<TelemetryEntry> finish({
    required DateTime ended_at,
    required Duration elapsed,
    required Set<TelemetryFailure> failures,
  }) {
    final entries = _entries;
    if (entries == null) throw StateError('Storage is finalized.');
    _entries = null;
    return entries;
  }
}
