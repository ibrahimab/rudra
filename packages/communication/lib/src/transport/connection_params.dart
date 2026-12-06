import 'contracts/transport.dart';

/// Selects the transport for an explicit client connection attempt.
///
/// `communication` is the application-configured Communication client. Run
/// with a listening Rudra peer at the selected macOS socket path.
///
/// Example:
/// ```dart
/// final params = ConnectionParams(
///   transport: MacOsUnixTransport(
///     socket_path: '/private/tmp/example/rudra.sock',
///   ),
/// );
/// final session = await communication.connect(params); // returns: MessageSession
/// await session.close();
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
