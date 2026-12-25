/// Optional persistence for sealed reports on Dart VM platforms.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'rudra_telemetry.dart';

/// Bounded, versioned JSON archive for a single immutable report. Use a
/// private, trusted directory and codecs for every retained type. Files are
/// neither encrypted nor authoritative. Codec and I/O failures propagate.
///
/// ```dart
/// final archive = TelemetryArchive(encode: schema.encode, decode: schema.decode,
///   maximum_bytes: 1048576);
/// await archive.save(report, file);
/// final retained = await archive.read(file);
/// ```
final class TelemetryArchive {
  /// [encode] produces JSON-compatible records. [decode] validates them.
  /// [maximum_bytes] caps each file, including its metadata.
  TelemetryArchive({
    required this.encode,
    required this.decode,
    required this.maximum_bytes,
  }) {
    if (maximum_bytes <= 0) throw ArgumentError.value(maximum_bytes);
  }

  /// Maximum archive size to write or accept.
  final int maximum_bytes;

  /// Feature-owned, versioned record encoder.
  final Object Function(TelemetryRecord) encode;

  /// Feature-owned, validating record decoder.
  final TelemetryRecord Function(Object?) decode;

  static const _version = 'rudra.telemetry.v1';

  /// Writes [report] to a new [file]. Refuses overwrite and oversized
  /// archives. A failed disk write can leave an incomplete file.
  Future<void> save(TelemetryReport report, File file) async {
    final bytes = BytesBuilder(copy: false);
    void append(String fragment) {
      final chunk = utf8.encode(fragment);
      if (bytes.length + chunk.length > maximum_bytes) {
        throw StateError('Telemetry archive exceeds its byte budget.');
      }
      bytes.add(chunk);
    }

    append('[');
    append(
      jsonEncode([
        _version,
        report.id,
        report.started_at.toIso8601String(),
        report.ended_at.toIso8601String(),
        report.elapsed.inMicroseconds,
        [for (final failure in report.failures) failure.name],
        report.entries.length,
      ]),
    );
    for (final entry in report.entries) {
      append(',');
      append(jsonEncode([entry.execution_id, encode(entry.record)]));
    }
    append(']');
    await file.create(exclusive: true);
    await file.writeAsBytes(bytes.takeBytes(), flush: true);
  }

  /// Loads [file] with the same byte budget. Rejects a missing or inconsistent
  /// header and truncated data. Retains the original integrity evidence.
  Future<TelemetryReport> read(File file) async {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in file.openRead()) {
      if (bytes.length + chunk.length > maximum_bytes) {
        throw const FormatException('Oversized telemetry archive.');
      }
      bytes.add(chunk);
    }
    final value = jsonDecode(utf8.decode(bytes.takeBytes()));
    if (value is List<Object?> && value.isNotEmpty) {
      if (value.first
          case [
            _version,
            String id,
            String start,
            String end,
            int elapsed,
            List<Object?> failures,
            int count,
          ]
          when elapsed >= 0 && count == value.length - 1) {
        final entries = <TelemetryEntry>[];
        for (final row in value.skip(1)) {
          if (row case [final String? execution, final payload]) {
            entries.add(
              TelemetryEntry(decode(payload), execution_id: execution),
            );
          } else {
            throw const FormatException('Malformed telemetry entry.');
          }
        }
        return TelemetryReport(
          id: id,
          started_at: DateTime.parse(start).toUtc(),
          ended_at: DateTime.parse(end).toUtc(),
          elapsed: Duration(microseconds: elapsed),
          entries: entries,
          failures: failures.map(
            (name) => TelemetryFailure.values.byName(name as String),
          ),
        );
      }
    }
    throw const FormatException('Invalid telemetry archive header.');
  }
}
