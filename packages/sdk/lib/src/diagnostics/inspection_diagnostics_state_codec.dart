import 'package:rudra_diagnostics/rudra_diagnostics.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';

import '../filesystem/messaging/serialization/inspection_issue_codec.dart';
import '../state/messaging/serialization/state_slice_codec.dart';

/// Serializes authoritative inspection diagnostic state.
///
/// Individual diagnostic records reuse the existing inspection issue
/// representation. Derived hierarchical groups are not serialized;
/// consumers can derive them from the retained diagnostic facts.
///
/// Example:
/// ```dart
/// const codec = InspectionDiagnosticsStateCodec();
/// const state = InspectionDiagnosticsState(execution: null);
///
/// final restored = codec.decode(codec.encode(state));
/// // returns: InspectionDiagnosticsState
///
/// assert(restored.execution == null);
/// ```
final class InspectionDiagnosticsStateCodec {
  /// Creates a stateless diagnostic state codec.
  const InspectionDiagnosticsStateCodec();

  static const _issue_codec = InspectionIssueCodec();

  /// Exact expected fields of an established execution payload.
  static const _execution_fields = {
    'execution_id',
    'base',
    'is_final',
    'records',
  };

  /// Feature-owned typed application-state codec registration.
  StateSliceCodec<InspectionDiagnosticsState> get slice_codec =>
      StateSliceCodec(
        key: InspectionDiagnosticsState.key,
        encode: encode,
        decode: decode,
      );

  /// Encodes [state] into a JSON-compatible diagnostic representation.
  ///
  /// Returns established empty state or the complete retained
  /// diagnostic aggregate collection.
  Map<String, Object?> encode(InspectionDiagnosticsState state) {
    final execution = state.execution;

    return {
      'execution': execution == null
          ? null
          : {
              'execution_id': execution.execution_id,
              'base': execution.base.value,
              'is_final': execution.is_final,
              if (execution.omitted > 0) 'omitted': execution.omitted,
              'records': execution.records.map(_encode_record).toList(),
            },
    };
  }

  /// Decodes [payload] into validated immutable diagnostic state.
  ///
  /// Throws [FormatException] for unsupported fields, invalid types,
  /// malformed inspection issues or inconsistent diagnostic records.
  InspectionDiagnosticsState decode(Object? payload) {
    if (payload is! Map<String, Object?> ||
        payload.length != 1 ||
        !payload.containsKey('execution')) {
      throw const FormatException('Invalid diagnostic state payload.');
    }

    final execution = payload['execution'];

    if (execution == null) {
      return const InspectionDiagnosticsState(execution: null);
    }

    if (execution is! Map<String, Object?> ||
        execution.length !=
            _execution_fields.length +
                (execution.containsKey('omitted') ? 1 : 0) ||
        !_execution_fields.every(execution.containsKey)) {
      throw const FormatException('Invalid diagnostic execution payload.');
    }

    final execution_id = execution['execution_id'];
    final base = execution['base'];
    final is_final = execution['is_final'];
    final records = execution['records'];
    final omitted = execution.containsKey('omitted') ? execution['omitted'] : 0;

    if (execution_id is! int ||
        base is! String ||
        is_final is! bool ||
        omitted is! int ||
        records is! List<Object?>) {
      throw const FormatException('Invalid diagnostic execution fields.');
    }

    try {
      return InspectionDiagnosticsState(
        execution: InspectionDiagnosticsSnapshot(
          execution_id: execution_id,
          base: TargetPath(base),
          is_final: is_final,
          records: records.map(_decode_record),
          omitted: omitted,
        ),
      );
    } on ArgumentError {
      throw const FormatException('Invalid diagnostic measurements.');
    }
  }

  /// Encodes one retained diagnostic [record].
  Map<String, Object?> _encode_record(InspectionDiagnostic record) {
    return {'issue': _issue_codec.encode(record.issue), 'count': record.count};
  }

  /// Decodes one retained diagnostic record from [payload].
  ///
  /// Throws [FormatException] for malformed record fields.
  InspectionDiagnostic _decode_record(Object? payload) {
    if (payload is! Map<String, Object?> ||
        payload.length != 2 ||
        !payload.containsKey('issue') ||
        !payload.containsKey('count')) {
      throw const FormatException('Invalid diagnostic record.');
    }

    final count = payload['count'];

    if (count is! int) {
      throw const FormatException('Invalid diagnostic record count.');
    }

    return InspectionDiagnostic(
      issue: _issue_codec.decode(payload['issue']),
      count: count,
    );
  }
}
