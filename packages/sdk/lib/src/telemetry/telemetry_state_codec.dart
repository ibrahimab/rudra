import 'package:rudra_target_contracts/rudra_target_contracts.dart';

import '../state/messaging/serialization/state_slice_codec.dart';

import 'sampling/execution_telemetry_snapshot.dart';
import 'execution/execution_telemetry_status.dart';
import 'telemetry_state.dart';

/// Serializes and validates the telemetry application-state contribution.
///
/// The codec owns telemetry payload semantics. Composite serialization
/// remains entirely independent of this feature.
///
/// Example:
/// ```dart
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// void main() {
///   const telemetry = TelemetryState(execution: null); // returns: TelemetryState
///
///   final codec = TelemetryStateCodec(); // returns: TelemetryStateCodec
///   final restored = codec.decode(codec.encode(telemetry)); // returns: TelemetryState
///   assert(restored.execution == null); // expected: true
/// }
/// ```
///
/// On the wire, durations are integer microseconds and status is the enum
/// name. Payloads must contain exactly the expected fields. A null execution
/// represents established empty state. A non-null execution is constructed
/// through the same validators used by local sampling.
final class TelemetryStateCodec {
  /// Creates a stateless telemetry serializer.
  const TelemetryStateCodec();

  /// Registers the feature-owned typed application-state codec.
  StateSliceCodec<TelemetryState> get slice_codec =>
      StateSliceCodec(key: TelemetryState.key, encode: encode, decode: decode);

  /// Required execution payload fields.
  static const _execution_fields = {
    'execution_id',
    'status',
    'regular_files',
    'directories',
    'other_entries',
    'inspection_issues',
    'logical_bytes',
    'missing_logical_sizes',
    'elapsed_microseconds',
    'sample_microseconds',
    'sample_observations',
    'latest_path',
  };

  /// Converts [state] into a deterministic JSON-compatible representation.
  ///
  /// Derived counts and throughput are reconstructed from their measurements
  /// instead of being serialized as independently mutable values.
  Map<String, Object?> encode(TelemetryState state) {
    final execution = state.execution;

    return {
      'execution': execution == null
          ? null
          : {
              'execution_id': execution.execution_id,
              'status': execution.status.name,
              'regular_files': execution.regular_files,
              'directories': execution.directories,
              'other_entries': execution.other_entries,
              'inspection_issues': execution.inspection_issues,
              'logical_bytes': execution.logical_bytes,
              'missing_logical_sizes': execution.missing_logical_sizes,
              'elapsed_microseconds': execution.elapsed.inMicroseconds,
              'sample_microseconds': execution.sample_elapsed.inMicroseconds,
              'sample_observations': execution.sample_observations,
              'latest_path': execution.latest_path?.value,
            },
    };
  }

  /// Reconstructs immutable telemetry state from [payload].
  ///
  /// Returns established empty state or a validated execution snapshot.
  /// Throws [FormatException] for unsupported fields, invalid types,
  /// unknown statuses or inconsistent measurements.
  TelemetryState decode(Object? payload) {
    if (payload is! Map<String, Object?> ||
        payload.length != 1 ||
        !payload.containsKey('execution')) {
      throw const FormatException('Invalid telemetry state payload.');
    }

    final execution = payload['execution'];

    if (execution == null) {
      return const TelemetryState(execution: null);
    }

    // Check the exact field set before interpreting nullable values. A missing
    // latest_path key must be distinguishable from an explicit null value.
    if (execution is! Map<String, Object?> ||
        execution.length != _execution_fields.length ||
        !_execution_fields.every(execution.containsKey)) {
      throw const FormatException('Invalid telemetry execution payload.');
    }

    final latest_path = execution['latest_path'];
    final status = execution['status'];

    if ((latest_path != null && latest_path is! String) || status is! String) {
      throw const FormatException('Invalid telemetry path or status.');
    }

    try {
      return TelemetryState(
        execution: ExecutionTelemetrySnapshot(
          execution_id: _integer(execution, 'execution_id'),
          status: ExecutionTelemetryStatus.values.byName(status),
          regular_files: _integer(execution, 'regular_files'),
          directories: _integer(execution, 'directories'),
          other_entries: _integer(execution, 'other_entries'),
          inspection_issues: _integer(execution, 'inspection_issues'),
          logical_bytes: _integer(execution, 'logical_bytes'),
          missing_logical_sizes: _integer(execution, 'missing_logical_sizes'),
          elapsed: Duration(
            microseconds: _integer(execution, 'elapsed_microseconds'),
          ),
          sample_elapsed: Duration(
            microseconds: _integer(execution, 'sample_microseconds'),
          ),
          sample_observations: _integer(execution, 'sample_observations'),
          latest_path: latest_path == null
              ? null
              : TargetPath(latest_path as String),
        ),
      );
    } on ArgumentError {
      throw const FormatException('Invalid telemetry execution measurements.');
    }
  }

  /// Reads a required integer [field] from [payload].
  ///
  /// Throws [FormatException] for an incompatible representation.
  static int _integer(Map<String, Object?> payload, String field) {
    final value = payload[field];

    if (value is! int) {
      throw FormatException('Invalid telemetry integer: $field.');
    }

    return value;
  }
}
