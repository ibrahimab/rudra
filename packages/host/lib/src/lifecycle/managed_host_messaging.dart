import 'dart:io';

import 'package:rudra_communication/rudra_communication.dart';
import 'package:rudra_sdk/rudra_sdk.dart';

/// Host process control on the same authenticated session as application IPC.
final class ManagedHostMessaging implements ApplicationRequestHandlerModule {
  /// Supplies [shutdown] only when running the managed host entrypoint.
  const ManagedHostMessaging(this.shutdown);

  /// Requests the normal host disposal path.
  final void Function()? shutdown;

  @override
  String get module_id => 'rudra.host.process';

  @override
  void register_codecs(MessageCodecRegistry registry) {
    registry
      ..register_request<ManagedHostProcess, ManagedHostRequest>(
        const _RequestCodec(),
      )
      ..register_response<ManagedHostProcess>(const _ResponseCodec());
  }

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
final class ManagedHostRequest implements Request<ManagedHostProcess> {
  /// A missing [stop_pid] requests only process identification.
  const ManagedHostRequest({this.stop_pid});

  /// The managed process the caller has prepared to observe.
  final int? stop_pid;
}

/// Identifies a managed process in an authenticated response.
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
