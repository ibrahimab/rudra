import 'dart:io';

import 'package:rudra_communication/rudra_communication.dart';
import 'package:rudra_sdk/rudra_sdk.dart';

/// Host process control on the same authenticated session as application IPC.
///
/// The native host adds the managed PID and shutdown handlers to its
/// authenticated application session. Client composition registers the matching
/// codecs.
///
/// `shutdown` is the owned foreground host's termination callback. Register
/// the module in that host's transport configuration.
///
/// Example:
/// ```dart
/// final module = ManagedHostMessaging(shutdown);
/// final codecs = create_application_message_codecs(
///   modules: [...standard_messaging_modules(), module],
/// ); // returns: MessageCodecRegistry
/// ```
final class ManagedHostMessaging implements ApplicationRequestHandlerModule {
  /// Supplies [shutdown] only when running the managed host entrypoint.
  const ManagedHostMessaging(this.shutdown);

  /// Requests the normal host disposal path.
  final void Function()? shutdown;

  /// Stable registry identifier for the managed host control contribution.
  @override
  String get module_id => 'rudra.host.process';

  /// Registers the managed host request and response codecs in [registry]
  /// before it is frozen.
  @override
  void register_codecs(MessageCodecRegistry registry) {
    registry
      ..register_request<ManagedHostProcess, ManagedHostRequest>(
        const _RequestCodec(),
      )
      ..register_response<ManagedHostProcess>(const _ResponseCodec());
  }

  /// Registers the managed host handlers in [registry] using the trusted
  /// application context supplied by the host.
  @override
  void register_handlers(
    RequestHandlerRegistry registry,
    ApplicationRequestContext context,
  ) {
    registry.register<ManagedHostProcess, ManagedHostRequest>((
      request,
      session,
    ) {
      context.require_authorized_peer(session);
      final stop = shutdown;
      if (request.stop_pid case final target?) {
        if (stop == null || target != pid) {
          throw StateError('The request does not target this managed host.');
        }
        stop();
      }
      return ManagedHostProcess(stop == null ? null : pid);
    });
  }
}

/// Reads the managed PID or requests shutdown of that PID on this session.
///
/// A client can ask for process identity before issuing a shutdown request tied
/// to that concrete managed PID.
///
/// `session` is the authenticated host session with the managed-host codecs.
/// Omitting `stop_pid` requests the host's current PID.
///
/// Example:
/// ```dart
/// final process = await session.request(const ManagedHostRequest());
/// // returns: ManagedHostProcess
/// final pid = process.pid;
/// ```
final class ManagedHostRequest implements Request<ManagedHostProcess> {
  /// A missing [stop_pid] requests only process identification.
  const ManagedHostRequest({this.stop_pid});

  /// The managed process the caller has prepared to observe.
  final int? stop_pid;
}

/// Identifies a managed process in an authenticated response.
///
/// A shutdown caller compares the acknowledged PID with the managed process it
/// contacted before awaiting native exit.
///
/// `session` is the authenticated host session with the managed-host codecs.
/// A PID in the response identifies that running host.
///
/// Example:
/// ```dart
/// final ManagedHostProcess process = await session.request(
///   const ManagedHostRequest(),
/// );
/// final host_pid = process.pid;
/// ```
final class ManagedHostProcess implements Response {
  /// A null [pid] identifies an independently started foreground host.
  const ManagedHostProcess(this.pid);

  /// The managed process PID, when available.
  final int? pid;
}

final class _RequestCodec implements MessageCodec<ManagedHostRequest> {
  const _RequestCodec();

  @override
  String get type_id => 'rudra.host.process.request.v1';

  @override
  ManagedHostRequest decode(Object? payload) =>
      ManagedHostRequest(stop_pid: _decode_pid(payload));

  @override
  Object? encode(ManagedHostRequest message) => message.stop_pid;
}

final class _ResponseCodec implements MessageCodec<ManagedHostProcess> {
  const _ResponseCodec();

  @override
  String get type_id => 'rudra.host.process.response.v1';

  @override
  ManagedHostProcess decode(Object? payload) =>
      ManagedHostProcess(_decode_pid(payload));

  @override
  Object? encode(ManagedHostProcess message) => message.pid;
}

int? _decode_pid(Object? payload) {
  if (payload == null ||
      payload is int && payload > 0 && payload <= 0x7fffffff) {
    return payload as int?;
  }
  throw const FormatException('Invalid host PID.');
}
