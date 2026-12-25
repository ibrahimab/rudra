part of '../scan_service.dart';

/// One bounded terminal transfer per admitted scan. Ordinary reads never
/// include capture records or serialize the report a second time.
enum _BatchStatus { pending, ready, unavailable }

final class _CaptureBatch implements Response {
  const _CaptureBatch(
    this.status, {
    this.records = const [],
    this.failures = const {},
  });
  final _BatchStatus status;
  final List<TelemetryRecord> records;
  final Set<TelemetryFailure> failures;
}

/// Opt-in admission uses a distinct wire identity on the same scan slot.
final class _CaptureStart implements Request<_ScanResponse> {
  const _CaptureStart(this.base, this.capture_id, this.types);
  final String base;
  final String capture_id;
  final List<String>? types;
}

final class _CaptureStartCodec implements MessageCodec<_CaptureStart> {
  const _CaptureStartCodec();
  @override
  String get type_id => 'rudra.scan.capture.start.v1';
  @override
  Object encode(_CaptureStart request) => [
    request.base,
    request.capture_id,
    request.types,
  ];
  @override
  _CaptureStart decode(Object? payload) {
    if (payload case [String base, String capture, final selection]
        when _valid_scan_argument(base) && _valid_correlation(capture)) {
      if (selection == null) return _CaptureStart(base, capture, null);
      if (_valid_selection(selection)) {
        return _CaptureStart(
          base,
          capture,
          List<String>.from(selection as List),
        );
      }
    }
    throw const FormatException('Invalid scan capture admission.');
  }
}

bool _valid_selection(Object? selection) =>
    selection is List<Object?> &&
    selection.length <= ScanCaptureSchema.maximum_types &&
    selection.every(
      (id) =>
          id is String &&
          id.isNotEmpty &&
          id.length <= ScanCaptureSchema.maximum_id_length,
    );

final class _CaptureRead implements Request<_CaptureBatch> {
  const _CaptureRead(
    this.capture_id,
    this.scan_id, {
    this.release = false,
    this.restrict,
  });
  final String capture_id;
  final String scan_id;
  final bool release;
  final List<String>? restrict;
}

final class _CaptureReadCodec implements MessageCodec<_CaptureRead> {
  const _CaptureReadCodec();
  @override
  String get type_id => 'rudra.scan.capture.read.v1';
  @override
  Object encode(_CaptureRead message) => [
    message.capture_id,
    message.scan_id,
    message.release,
    if (message.restrict != null) message.restrict,
  ];
  @override
  _CaptureRead decode(Object? payload) {
    if (payload case [String capture, String scan, bool release]
        when _valid_correlation(capture) && _valid_correlation(scan)) {
      return _CaptureRead(capture, scan, release: release);
    }
    if (payload
        case [String capture, String scan, false, List<Object?> restrict]
        when _valid_correlation(capture) &&
            _valid_correlation(scan) &&
            _valid_selection(restrict)) {
      return _CaptureRead(capture, scan, restrict: List<String>.from(restrict));
    }
    throw const FormatException('Invalid scan capture reference.');
  }
}

// Request identities are canonical UUIDs, including when a live-only SDK
// observation requests a transient batch without a report.
final _correlation_pattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);
bool _valid_correlation(String value) =>
    value.length == 36 && _correlation_pattern.hasMatch(value);

final class _CaptureBatchCodec implements MessageCodec<_CaptureBatch> {
  _CaptureBatchCodec(this.schema);
  final ScanCaptureSchema schema;

  // Reserve most of the default 1 MiB frame for envelope and transport policy.
  static const _payload_budget = 256 * 1024;
  @override
  String get type_id => 'rudra.scan.capture.batch.v1';

  @override
  Object encode(_CaptureBatch message) {
    final encoded = <Object>[];
    final failures = {...message.failures};
    var remaining = _payload_budget;
    for (final record in message.records) {
      try {
        final value = schema.encode(record);
        final bytes = utf8.encode(jsonEncode(value)).length + 1;
        if (bytes > remaining) {
          failures.add(TelemetryFailure.capacity);
          break;
        }
        remaining -= bytes;
        encoded.add(value);
      } catch (_) {
        failures.add(TelemetryFailure.representation);
      }
    }
    return [
      message.status.name,
      encoded,
      [for (final f in failures) f.name],
    ];
  }

  @override
  _CaptureBatch decode(Object? payload) {
    if (payload case [String name, List<Object?> entries, List<Object?> issues]
        when entries.length <= _SessionCaptures.record_limit &&
            issues.length <= TelemetryFailure.values.length) {
      final status = _BatchStatus.values.byName(name);
      if (status != _BatchStatus.ready &&
          (entries.isNotEmpty || issues.isNotEmpty)) {
        throw const FormatException('Unexpected scan capture payload.');
      }
      final failures = {
        for (final issue in issues)
          TelemetryFailure.values.byName(issue as String),
      };
      final records = <TelemetryRecord>[];
      for (final entry in entries) {
        try {
          records.add(schema.decode(entry));
        } catch (_) {
          failures.add(TelemetryFailure.representation);
        }
      }
      return _CaptureBatch(status, records: records, failures: failures);
    }
    throw const FormatException('Invalid scan capture batch.');
  }
}
