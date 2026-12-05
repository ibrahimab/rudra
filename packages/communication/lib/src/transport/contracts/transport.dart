import 'transport_connection.dart';
import 'transport_listener.dart';

/// Establishes authenticated bidirectional communication endpoints.
///
/// Concrete implementations retain their endpoint configuration,
/// authentication requirements and native connectivity mechanisms.
///
/// Listener initialization requires exclusive ownership of the
/// configured endpoint. Outbound connectivity establishes an
/// authenticated connection to an existing endpoint.
///
/// Supply an inactive transport configured for a disposable endpoint with all
/// prerequisites satisfied.
///
/// ```dart
/// import 'package:rudra_communication/rudra_communication.dart';
///
/// Future<void> main() async {
///   Future<void> probe_transport(Transport transport) async {
///     final listener = await transport.listen(); // returns: TransportListener
///     try {
///       final connection = await transport.connect(); // returns: TransportConnection
///       await connection.close();
///     } finally {
///       await listener.close();
///     }
///   }
/// }
/// ```
abstract interface class Transport {
  /// Opens the configured authenticated listening endpoint.
  ///
  /// Returns a listener accepting only authorized peers.
  /// Successful initialization transfers ownership of the listener
  /// to the caller.
  ///
  /// Failed initialization must release communication resources
  /// acquired during the attempt before propagating the failure.
  ///
  /// Configuration, authentication infrastructure and endpoint
  /// initialization failures propagate to the caller.
  Future<TransportListener> listen();

  /// Establishes an authenticated connection to the configured endpoint.
  ///
  /// Returns a connection whose remote identity has been verified
  /// against the transport's trusted authentication configuration.
  ///
  /// Successful establishment transfers connection ownership to
  /// the caller.
  ///
  /// Failed establishment must release all connection resources
  /// acquired during the attempt.
  ///
  /// Connecting preserves ownership and integrity of the remote
  /// listening endpoint.
  ///
  /// Configuration, authentication and connection failures
  /// propagate to the caller.
  Future<TransportConnection> connect();
}

/// Indicates that resources acquired during transport startup may remain live.
///
/// A transport throws this when cleanup itself fails following an unsuccessful
/// listen or connect. Owners retain their disposal boundary on this failure.
///
/// Example:
/// ```dart
/// import 'package:rudra_communication/rudra_communication.dart';
///
/// void main() {
///   throw TransportDisposalException(
///     StateError('Startup failed.'),
///     StateError('Close failed.'),
///   ); // throws: TransportDisposalException
/// }
/// ```
final class TransportDisposalException implements Exception {
  /// Records both failures from one unsuccessful transport startup.
  ///
  /// [cause] is the original startup failure.
  /// [disposal_error] describes the failed cleanup.
  const TransportDisposalException(this.cause, this.disposal_error);

  /// Original startup or connection failure.
  final Object cause;

  /// Error encountered releasing the acquired resources.
  final Object disposal_error;

  /// Formats both failures for diagnostics. Use the exception fields for
  /// programmatic handling.
  @override
  String toString() =>
      'Transport startup failed ($cause) and disposal failed ($disposal_error).';
}
