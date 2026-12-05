import '../../slices/state_slice.dart';

/// Registers feature-owned serialization for application state of type [T].
///
/// The typed callbacks retain the relationship between the key and the
/// concrete value when registrations are collected heterogeneously. Features
/// own payload validation and deterministic, JSON-compatible encoding.
///
/// Example:
/// ```dart
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// void main() {
///   final telemetry_codec = StateSliceCodec(
///     key: TelemetryState.key,
///     encode: const TelemetryStateCodec().encode,
///     decode: const TelemetryStateCodec().decode,
///   ); // returns: StateSliceCodec<TelemetryState>
///   assert(telemetry_codec.key == TelemetryState.key); // expected: true
/// }
/// ```
final class StateSliceCodec<T extends StateSlice> {
  /// Registers [encode] and [decode] for [key].
  ///
  /// [wire_id] defaults to the stable key identifier. A feature can set it to
  /// an established wire field to preserve protocol compatibility.
  ///
  /// Throws [StateError] for a widened or conflicting key type.
  /// Throws [ArgumentError] for a blank or whitespace-padded wire identifier.
  StateSliceCodec({
    required this.key,
    required Object? Function(T) encode,
    required T Function(Object?) decode,
    String? wire_id,
  }) : wire_id = wire_id ?? key.id,
       _encode = encode,
       _decode = decode {
    if (key.slice_type != T) {
      throw StateError(
        'Application state codec ${key.id} requires the exact slice type.',
      );
    }

    if (this.wire_id.isEmpty || this.wire_id.trim() != this.wire_id) {
      throw ArgumentError.value(
        wire_id,
        'wire_id',
        'Invalid state slice wire identifier.',
      );
    }
  }

  /// Feature-owned identity of the represented slice.
  final StateSliceKey<T> key;

  /// Field name used in composite communication payloads.
  final String wire_id;

  /// Encodes the concrete state as a deterministic, JSON-compatible value.
  final Object? Function(T) _encode;

  /// Validates a feature payload and reconstructs its concrete state.
  final T Function(Object?) _decode;

  /// Encodes the concrete value in [binding].
  ///
  /// Throws [StateError] if the binding belongs to another slice or has an
  /// incompatible type. Feature serialization failures propagate.
  Object? encode_binding(StateSliceBinding<StateSlice> binding) {
    if (binding.key != key) {
      throw StateError('Incompatible application state binding for ${key.id}.');
    }

    return _encode(key.require_type(binding.value));
  }

  /// Decodes [payload] to a concrete, typed binding.
  ///
  /// The feature decoder throws [FormatException] for invalid input.
  /// Throws [StateError] if the decoder violates its exact type contract.
  StateSliceBinding<T> decode_binding(Object? payload) =>
      StateSliceBinding<T>(key: key, value: _decode(payload));
}
