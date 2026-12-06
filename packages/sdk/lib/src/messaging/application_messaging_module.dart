import 'package:rudra_communication/rudra_communication.dart';

/// Contributes feature-owned application messaging capabilities.
///
/// Each module registers the message codecs required by its
/// application feature. The same contributions can be consumed
/// by host and client communication configurations.
///
/// Registration describes message representations without
/// executing application operations or acquiring resources.
///
/// For a feature module, register each request with its response type and add a
/// codec for that response. On the host, register the handler under the same
/// request type. The codec registry resolves incoming message identifiers
/// before dispatch.
///
/// `feature_module` is the feature's module. Use it alongside the standard
/// modules to build a frozen codec registry.
///
/// Example:
/// ```dart
/// final codecs = create_application_message_codecs(
///   modules: [...standard_messaging_modules(), feature_module],
/// ); // returns: MessageCodecRegistry
/// assert(codecs.is_frozen);
/// ```
abstract interface class ApplicationMessagingModule {
  /// Stable identifier of the contributing messaging module.
  ///
  /// Identifiers must be nonblank and unique within an
  /// application messaging configuration.
  String get module_id;

  /// Contributes feature-owned codecs to [registry].
  ///
  /// The supplied registry remains mutable throughout contribution
  /// collection. The application composition boundary owns its
  /// configuration lifecycle and final validation.
  ///
  /// Implementations must neither freeze nor retain the registry.
  ///
  /// Registration failures propagate to the composition boundary.
  void register_codecs(MessageCodecRegistry registry);
}
