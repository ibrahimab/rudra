import 'package:rudra_communication/rudra_communication.dart';

import '../../messaging/application_request_context.dart';
import '../../messaging/application_request_handler_module.dart';

import 'serialization/rudra_state_codec.dart';

import 'read/state_read_request.dart';
import 'read/state_read_response.dart';
import 'read/codecs/state_read_request_codec.dart';
import 'read/codecs/state_read_response_codec.dart';

/// Contributes composite application state messaging capabilities.
///
/// The supplied composite codec determines the required state slices for
/// read responses.
///
/// Hosts additionally register the authoritative read handler using
/// their retained application context.
///
/// Example:
/// ```dart
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// void main() {
///   final state_codec = RudraStateCodec(
///     codecs: [const TelemetryStateCodec().slice_codec],
///   ); // returns: RudraStateCodec
///
///   final codecs = create_application_message_codecs(
///     modules: [StateMessagingModule(state_codec: state_codec)],
///   ); // returns: MessageCodecRegistry
/// }
/// ```
final class StateMessagingModule implements ApplicationRequestHandlerModule {
  /// Creates a composite application state messaging module.
  ///
  /// [state_codec] supplies validated composite serialization. Construction
  /// does not read state or acquire communication or persistence resources.
  const StateMessagingModule({required RudraStateCodec state_codec})
    : _state_codec = state_codec;

  /// Composite state codec used by read responses.
  final RudraStateCodec _state_codec;

  /// Stable identifier of the application state messaging contribution.
  @override
  String get module_id => 'rudra.state.messaging';

  /// Contributes application state message codecs to [registry].
  ///
  /// The application composition boundary validates and freezes
  /// the completed message configuration.
  ///
  /// Registration failures propagate from the supplied registry.
  @override
  void register_codecs(MessageCodecRegistry registry) {
    registry
      ..register_request<StateReadResponse, StateReadRequest>(
        const StateReadRequestCodec(),
      )
      ..register_response<StateReadResponse>(
        StateReadResponseCodec(state_codec: _state_codec),
      );
  }

  /// Contributes the authoritative state-read handler to [registry].
  ///
  /// [context] supplies the composite state query and authenticated owner.
  ///
  /// Returns verified composite state through the existing response
  /// contract. Restoration and integrity failures propagate rather
  /// than being represented as verified absence.
  ///
  /// Registration performs no state reads.
  @override
  void register_handlers(
    RequestHandlerRegistry registry,
    ApplicationRequestContext context,
  ) {
    registry.register<StateReadResponse, StateReadRequest>((
      request,
      session,
    ) async {
      context.require_authorized_peer(session);

      final state = await context.read_state();

      return StateReadResponse(state: state);
    });
  }
}
