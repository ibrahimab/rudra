import 'transport_connection.dart';

/// Accepts authenticated connections within a communication scope.
///
/// Retains the native listener and its outstanding connections
/// until the owning consumer releases the listener.
///
/// Supply a configured transport, an owner for each accepted connection and a
/// future that completes on shutdown.
///
/// ```dart
/// import 'package:rudra_communication/rudra_communication.dart';
///
/// Future<void> main() async {
///   Future<void> consume_connections(
///     Transport transport,
///     void Function(TransportConnection) handle_connection,
///     Future<void> shutdown,
///   ) async {
///     final listener = await transport.listen(); // returns: TransportListener
///     final subscription = listener.connections.listen(handle_connection);
///     // returns: StreamSubscription<TransportConnection>
///     try {
///       await shutdown;
///     } finally {
///       try {
///         await subscription.cancel();
///       } finally {
///         await listener.close();
///       }
///     }
///   }
/// }
/// ```
abstract interface class TransportListener {
  /// Single-subscription stream of authorized connections.
  ///
  /// Rejected peers are excluded from this stream.
  /// Listener-level failures are delivered as stream errors.
  Stream<TransportConnection> get connections;

  /// Stops acceptance and closes outstanding connections.
  ///
  /// Returns after releasing native listener, connection and
  /// endpoint resources.
  ///
  /// Disposal is supported before or after stream subscription.
  /// Repeated calls must be safe.
  ///
  /// Resource disposal failures propagate to the caller.
  Future<void> close();
}
