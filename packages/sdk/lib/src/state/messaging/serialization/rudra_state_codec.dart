import '../../rudra_state.dart';
import '../../slices/state_slice.dart';
import 'state_slice_codec.dart';

/// Serializes a fixed composition of required application-state slices.
///
/// Feature codecs reconstruct concrete domain values and validate their own
/// representations. This codec validates exactly which slices are present.
///
/// Example:
/// ```dart
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// void main() {
///   const telemetry = TelemetryState(execution: null); // returns: TelemetryState
///   final state = RudraState(
///     required_slices: [TelemetryState.key],
///     slices: [StateSliceBinding(key: TelemetryState.key, value: telemetry)],
///   ); // returns: RudraState
///   final state_codec = RudraStateCodec(
///     codecs: [const TelemetryStateCodec().slice_codec],
///   ); // returns: RudraStateCodec
///   final restored = state_codec.decode(state_codec.encode(state)); // returns: RudraState
///   assert(restored.telemetry.execution == null); // expected: true
/// }
/// ```
final class RudraStateCodec {
  /// Captures the required [codecs] in deterministic wire-field order.
  ///
  /// Throws [StateError] for empty registration or duplicate wire fields,
  /// slice identifiers or concrete types.
  factory RudraStateCodec({
    required Iterable<StateSliceCodec<StateSlice>> codecs,
  }) {
    final by_wire = <String, StateSliceCodec<StateSlice>>{};
    final ids = <String>{};
    final types = <Type>{};

    for (final codec in codecs) {
      final key = codec.key;
      if (!ids.add(key.id)) {
        throw StateError(
          'Duplicate application state codec identifier: ${key.id}.',
        );
      }
      if (!types.add(key.slice_type)) {
        throw StateError(
          'Duplicate application state codec type: ${key.slice_type}.',
        );
      }
      if (by_wire.containsKey(codec.wire_id)) {
        throw StateError(
          'Duplicate application state wire field: ${codec.wire_id}.',
        );
      }
      by_wire[codec.wire_id] = codec;
    }

    if (by_wire.isEmpty) {
      throw StateError(
        'Application state serialization requires at least one codec.',
      );
    }

    final wire_ids = by_wire.keys.toList()..sort();
    return RudraStateCodec._(
      Map.unmodifiable({for (final id in wire_ids) id: by_wire[id]!}),
      Set.unmodifiable(ids),
    );
  }

  /// Retains the validated wire registry and supported slice identifiers.
  RudraStateCodec._(this._by_wire, this._slice_ids);

  /// Required codec registrations indexed and ordered by wire field.
  final Map<String, StateSliceCodec<StateSlice>> _by_wire;

  /// Stable slice identities accepted for encoding.
  final Set<String> _slice_ids;

  /// Required typed identities used to construct compatible snapshots.
  Iterable<StateSliceKey<StateSlice>> get required_slices =>
      _by_wire.values.map((codec) => codec.key);

  /// Encodes [state] in deterministic wire-field order.
  ///
  /// Throws [StateError] for unsupported, missing or incompatible slices.
  /// Feature serialization failures propagate.
  Map<String, Object?> encode(RudraState state) {
    final bindings = <String, StateSliceBinding<StateSlice>>{};
    for (final binding in state.slice_bindings) {
      final id = binding.key.id;
      if (!_slice_ids.contains(id)) {
        throw StateError('Unsupported application state slice: $id.');
      }
      bindings[id] = binding;
    }

    return {
      for (final codec in _by_wire.values)
        codec.wire_id: codec.encode_binding(
          bindings[codec.key.id] ??
              (throw StateError(
                'Missing application state slice: ${codec.key.id}.',
              )),
        ),
    };
  }

  /// Reconstructs immutable, typed application state from [payload].
  ///
  /// Throws [FormatException] for malformed, missing or unsupported wire
  /// fields and invalid feature payloads. Feature type violations propagate.
  RudraState decode(Object? payload) {
    if (payload is! Map<String, Object?>) {
      throw const FormatException('Invalid Rudra application state payload.');
    }

    for (final id in payload.keys) {
      if (!_by_wire.containsKey(id)) {
        throw FormatException('Unsupported application state wire field: $id.');
      }
    }

    for (final id in _by_wire.keys) {
      // An explicitly present null still belongs to the feature decoder.
      if (!payload.containsKey(id)) {
        throw FormatException('Missing application state wire field: $id.');
      }
    }

    return RudraState(
      required_slices: required_slices,
      slices: [
        for (final codec in _by_wire.values)
          codec.decode_binding(payload[codec.wire_id]),
      ],
    );
  }
}
