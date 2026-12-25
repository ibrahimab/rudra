import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_telemetry/rudra_telemetry.dart';
import 'package:rudra_traversal/rudra_traversal.dart';

import '../../filesystem/filesystem_telemetry.dart';
import '../../filesystem/messaging/serialization/filesystem_entry_codec.dart';
import '../../filesystem/messaging/serialization/inspection_issue_codec.dart';
import '../../telemetry/execution_sample_record.dart';
import '../../telemetry/telemetry_state.dart';
import '../../telemetry/telemetry_state_codec.dart';
import '../scan_models.dart';
import '../scan_telemetry.dart';

/// Explicit, versioned representation of an exact record type on the scan
/// capture transport. Install matching codecs on the host and frontend.
final class ScanCaptureRecordCodec<T extends TelemetryRecord> {
  /// Binds [id] to feature-owned [encode] and [decode] functions.
  const ScanCaptureRecordCodec(this.id, this.encode, this.decode);

  /// Stable wire identifier including schema version.
  final String id;

  /// Encodes an immutable record as a JSON-compatible message payload.
  final Object Function(T) encode;

  /// Validates a payload and returns an immutable record.
  final T Function(Object?) decode;

  /// Exact type of this binding even after widening the codec reference.
  Type get record_type => T;

  /// Reified type for matching frontend subscriptions to wire registrations.
  TelemetryRecordType<T> get interest => TelemetryRecordType<T>();
  Object _encode_record(TelemetryRecord record) => encode(record as T);
}

/// Frozen wire registry shared by scan capture request handlers and clients.
final class ScanCaptureSchema {
  /// Composes standard representations and [additional] feature contributions.
  ScanCaptureSchema(
    Iterable<ScanCaptureRecordCodec<TelemetryRecord>> additional,
  ) {
    for (final codec in [..._standard, ...additional]) {
      if (codec.id.trim().isEmpty ||
          codec.id.length > maximum_id_length ||
          _readers.length >= maximum_types ||
          _readers.containsKey(codec.id) ||
          _writers.containsKey(codec.record_type)) {
        throw ArgumentError(
          'Invalid or duplicate scan capture codec: ${codec.id}',
        );
      }
      _readers[codec.id] = codec;
      _writers[codec.record_type] = codec;
    }
  }

  /// Protocol bound on independently selectable record types.
  static const maximum_types = 128;

  /// Protocol bound on a versioned type identifier.
  static const maximum_id_length = 96;

  /// Shared standard schema for compositions without additional codecs.
  static final standard = ScanCaptureSchema(const []);

  /// Snapshots the wire IDs selected by current [telemetry] demand. Null
  /// requests the full host set. When the client cannot name a requested
  /// type, the host must be able to report a missing representation.
  List<String>? select(Telemetry telemetry) {
    final selection = telemetry.capture_types;
    if (telemetry.capture_id != null &&
        (selection == null ||
            selection.any(
              (type) =>
                  type.includes(const TelemetryRecordType<TelemetryRecord>()) ||
                  !_readers.values.any(
                    (codec) => type.includes(codec.interest),
                  ),
            ))) {
      return null;
    }
    return [
      for (final codec in _readers.values)
        if (telemetry.wants_type(codec.interest)) codec.id,
    ];
  }

  /// Returns a typed selection for [id], or null for an unsupported schema.
  TelemetryRecordType? interest(String id) => _readers[id]?.interest;

  final _readers = <String, ScanCaptureRecordCodec<TelemetryRecord>>{};
  final _writers = <Type, ScanCaptureRecordCodec<TelemetryRecord>>{};

  /// Encodes [record], throwing for missing or failed representations.
  Object encode(TelemetryRecord record) {
    final codec = _writers[record.runtimeType];
    if (codec == null) throw UnsupportedError('Unregistered scan record.');
    return [codec.id, codec._encode_record(record)];
  }

  /// Validates [value] and dispatches to its feature-owned decoder.
  TelemetryRecord decode(Object? value) {
    if (value case [String tag, final payload]) {
      final codec = _readers[tag];
      if (codec != null) return codec.decode(payload);
    }
    throw const FormatException('Unknown scan capture record.');
  }

  static final _standard = <ScanCaptureRecordCodec<TelemetryRecord>>[
    ScanCaptureRecordCodec<TelemetryFilesystemEntry>(
      'rudra.entry.v1',
      (r) => const FilesystemEntryCodec().encode(r.entry),
      (p) => TelemetryFilesystemEntry(const FilesystemEntryCodec().decode(p)),
    ),
    ScanCaptureRecordCodec<TelemetryInspectionIssue>(
      'rudra.issue.v1',
      (r) => const InspectionIssueCodec().encode(r.issue),
      (p) => TelemetryInspectionIssue(const InspectionIssueCodec().decode(p)),
    ),
    ScanCaptureRecordCodec<TelemetryExecutionSample>(
      'rudra.sample.v1',
      (r) => const TelemetryStateCodec().encode(
        TelemetryState(execution: r.snapshot),
      ),
      (p) => TelemetryExecutionSample(
        const TelemetryStateCodec().decode(p).execution!,
      ),
    ),
    ScanCaptureRecordCodec<TelemetryScanLifecycle>(
      'rudra.scan.lifecycle.v1',
      (r) => [r.scan_id, r.status.name],
      (p) {
        if (p case [final String? id, String status]) {
          return TelemetryScanLifecycle(id, ScanStatus.values.byName(status));
        }
        throw const FormatException('Invalid scan lifecycle record.');
      },
    ),
    ScanCaptureRecordCodec<TelemetryTraversalResult>(
      'rudra.traversal.result.v1',
      (r) => [r.base.value, r.status.name, r.complete],
      (p) {
        if (p case [String base, String status, bool complete]) {
          return TelemetryTraversalResult(
            TargetPath(base),
            TraversalStatus.values.byName(status),
            complete,
          );
        }
        throw const FormatException('Invalid traversal result record.');
      },
    ),
  ];
}
