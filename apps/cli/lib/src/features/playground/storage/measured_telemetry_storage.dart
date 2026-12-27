import 'package:rudra_sdk/rudra_sdk.dart';

/// Measures admission attempts to a telemetry storage adapter.
///
/// Delegates storage and finalization to the wrapped adapter.
///
/// Example:
/// ```dart
/// final storage = MeasuredTelemetryStorage(
///   MemoryTelemetryStorage(100),
/// );
/// ```
final class MeasuredTelemetryStorage implements TelemetryCaptureStorage {
  /// Wraps [storage] and owns its capture lifecycle.
  MeasuredTelemetryStorage(this._storage);

  /// Underlying telemetry storage adapter.
  final TelemetryCaptureStorage _storage;

  int _append_attempts = 0;
  int _accepted_records = 0;

  /// Number of records submitted to the underlying adapter.
  int get append_attempts => _append_attempts;

  /// Number of records accepted by the underlying adapter.
  int get accepted_records => _accepted_records;

  /// Attempts to retain [entry].
  ///
  /// Returns whether the underlying adapter accepted the record.
  @override
  bool try_append(TelemetryEntry entry) {
    _append_attempts++;

    final accepted = _storage.try_append(entry);

    if (accepted) {
      _accepted_records++;
    }

    return accepted;
  }

  /// Finalizes the underlying capture and returns its retained entries.
  @override
  List<TelemetryEntry> finish({
    required DateTime ended_at,
    required Duration elapsed,
    required Set<TelemetryFailure> failures,
  }) {
    return _storage.finish(
      ended_at: ended_at,
      elapsed: elapsed,
      failures: failures,
    );
  }
}
