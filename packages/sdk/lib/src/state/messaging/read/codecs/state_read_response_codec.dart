import 'package:rudra_communication/rudra_communication.dart';

import '../../serialization/rudra_state_codec.dart';

import '../state_read_response.dart';

/// Serializes responses containing composite Rudra application state.
///
/// Delegates domain-state representation and concrete slice
/// reconstruction to the owned application state codec.
///
/// ```dart
/// import 'package:rudra_sdk/rudra_sdk.dart';
/// import 'package:rudra_sdk/src/state/messaging/read/codecs/state_read_response_codec.dart';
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
///   final codec = StateReadResponseCodec(state_codec: state_codec);
///   // returns: StateReadResponseCodec
///   final response = StateReadResponse(state: state); // returns: StateReadResponse
///   assert(
///     codec.decode(codec.encode(response)).state.telemetry.execution == null,
///   ); // expected: true
/// }
/// ```
final class StateReadResponseCodec implements MessageCodec<StateReadResponse> {
  /// Creates a State Read response codec using the configured [state_codec].
  const StateReadResponseCodec({required RudraStateCodec state_codec})
    : _state_codec = state_codec;

  /// Owned serializer for composite application state.
  final RudraStateCodec _state_codec;

  /// Stable wire identifier of the version 1 State Read response.
  @override
  String get type_id => 'rudra.state.read.response.v1';

  /// Converts [message] into its structured state representation.
  ///
  /// Returns the serialized composite application state.
  ///
  /// Domain serialization failures propagate.
  @override
  Map<String, Object?> encode(StateReadResponse message) {
    return _state_codec.encode(message.state);
  }

  /// Reconstructs a State Read response from [payload].
  ///
  /// Returns a response containing concrete reconstructed
  /// application state.
  ///
  /// Throws [FormatException] for malformed or unsupported
  /// application-state representations.
  ///
  /// Feature-owned codec contract violations propagate.
  @override
  StateReadResponse decode(Object? payload) {
    return StateReadResponse(state: _state_codec.decode(payload));
  }
}
