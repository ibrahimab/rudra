import 'contracts/transport.dart';

/// Selects the transport for an explicit client connection attempt.
///
/// ### Example
///
/// Passing this configuration to Communication.connect requires a listening
/// Rudra peer at the selected socket and a valid macOS socket directory.
///
/// ```dart
/// import 'package:rudra_communication/rudra_communication.dart';
///
/// void main() {
///   final params = ConnectionParams(
///     transport: MacOsUnixTransport(
///       socket_path: '/private/tmp/example/rudra.sock',
///     ),
///   ); // returns: ConnectionParams
///   print(params.transport); // prints: Instance of 'MacOsUnixTransport'
/// }
/// ```
final class ConnectionParams {
  /// Uses native local connectivity when [transport] is omitted.
  ///
  /// An explicit transport owns its endpoint configuration and authentication.
  /// It must support independent attempts if reused for reconnection.
  const ConnectionParams({this.transport});

  /// Optional configured transport for the next connection lifecycle.
  final Transport? transport;
}
