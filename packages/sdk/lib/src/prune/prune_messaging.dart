part of 'prune_service.dart';

/// Registers reusable pruning over the host's authenticated application IPC.
///
/// The transport does not carry an owner identifier supplied by a frontend.
/// Pruning review and confirmation use the authenticated session identity.
///
/// Example:
/// ```dart
/// final registry = MessageCodecRegistry();
/// const PruneMessagingModule().register_codecs(registry);
/// registry.freeze();
/// ```
final class PruneMessagingModule implements ApplicationRequestHandlerModule {
  /// Creates the stateless pruning messaging contribution.
  const PruneMessagingModule();

  /// Stable module identity.
  @override
  String get module_id => 'rudra.prune.messaging';

  /// Registers versioned pruning message codecs.
  @override
  void register_codecs(MessageCodecRegistry registry) {
    registry
      ..register_request<_PruneResponse, _PruneRequest>(
        const _PruneRequestCodec(),
      )
      ..register_response<_PruneResponse>(const _PruneResponseCodec());
  }

  /// Binds every request to the authoritative owner's gatekeeper.
  @override
  void register_handlers(
    RequestHandlerRegistry registry,
    ApplicationRequestContext context,
  ) {
    registry.register<_PruneResponse, _PruneRequest>((request, session) async {
      context.require_authorized_peer(session);
      final gatekeeper = context.pruning;
      if (gatekeeper == null) {
        return const _PruneResponse(rejection: PruneRejection.unavailable);
      }

      try {
        switch (request.action) {
          case _PruneAction.review:
            return _PruneResponse(
              review: await gatekeeper.review(
                request.argument as PruneSelection,
                session,
              ),
            );
          case _PruneAction.cancel:
            gatekeeper.cancel(request.argument as String, session);
            return const _PruneResponse();
          case _PruneAction.confirm:
            var connected = true;
            session.done.whenComplete(() {
              connected = false;
            }).ignore();
            return _PruneResponse(
              execution: await gatekeeper.confirm(
                request.argument as String,
                session,
                is_connected: () => connected,
              ),
            );
          case _PruneAction.read:
            return _PruneResponse(
              execution: await gatekeeper.read(request.argument as String),
            );
        }
      } on PruneRequestException catch (error) {
        return _PruneResponse(rejection: error.reason);
      }
    });
  }
}

/// Operations on a reusable pruning review or durable execution.
enum _PruneAction { review, cancel, confirm, read }

/// Request with a selection or review identity.
final class _PruneRequest implements Request<_PruneResponse> {
  /// Binds an action to its immutable argument.
  const _PruneRequest(this.action, this.argument);

  /// Requested authoritative operation.
  final _PruneAction action;

  /// Selection for review or operation identity otherwise.
  final Object argument;
}

/// Exactly one typed result or an empty acknowledgement.
final class _PruneResponse implements Response {
  /// Creates a typed response, leaving unused results absent.
  const _PruneResponse({this.rejection, this.review, this.execution});

  /// Expected request rejection when applicable.
  final PruneRejection? rejection;

  /// Complete reviewed set and its evidence.
  final PruneReview? review;

  /// Durable result for a confirmed or recovered execution.
  final PruneExecution? execution;
}

/// Wire representation of pruning admission and explicit confirmation.
final class _PruneRequestCodec implements MessageCodec<_PruneRequest> {
  /// Creates the stateless request codec.
  const _PruneRequestCodec();

  /// Stable versioned request wire identity.
  @override
  String get type_id => 'rudra.prune.request.v1';

  /// Encodes the action and corresponding argument.
  @override
  Object encode(_PruneRequest message) => [
    message.action.name,
    if (message.argument case final PruneSelection selection)
      const PruneRecordCodec().encode_selection(selection)
    else
      message.argument,
  ];

  /// Decodes a selection or bounded opaque execution identity.
  @override
  _PruneRequest decode(Object? payload) {
    if (payload case [String name, final argument]) {
      try {
        final action = _PruneAction.values.byName(name);
        if (action == _PruneAction.review) {
          return _PruneRequest(
            action,
            const PruneRecordCodec().decode_selection(argument),
          );
        }
        if (argument is String &&
            argument.isNotEmpty &&
            argument.length <= 64) {
          return _PruneRequest(action, argument);
        }
      } on ArgumentError {
        throw const FormatException('Unknown pruning action.');
      }
    }
    throw const FormatException('Invalid pruning request.');
  }
}

/// Wire representation of review, rejection and recorded execution outcomes.
final class _PruneResponseCodec implements MessageCodec<_PruneResponse> {
  /// Creates the stateless response codec.
  const _PruneResponseCodec();

  /// Stable versioned response wire identity.
  @override
  String get type_id => 'rudra.prune.response.v1';

  /// Encodes the applicable result.
  @override
  Object? encode(_PruneResponse message) {
    final codec = const PruneRecordCodec();
    if (message.rejection case final rejection?)
      return ['rejected', rejection.name];
    if (message.review case final review?)
      return ['review', codec.encode_review(review)];
    if (message.execution case final execution?)
      return ['execution', codec.encode(execution)];
    return null;
  }

  /// Decodes the discriminated result or throws [FormatException].
  @override
  _PruneResponse decode(Object? payload) {
    const codec = PruneRecordCodec();
    try {
      return switch (payload) {
        ['rejected', String reason] => _PruneResponse(
          rejection: PruneRejection.values.byName(reason),
        ),
        ['review', final review] => _PruneResponse(
          review: codec.decode_review(review),
        ),
        ['execution', final execution] => _PruneResponse(
          execution: codec.decode(execution),
        ),
        null => const _PruneResponse(),
        _ => throw const FormatException('Invalid pruning response.'),
      };
    } on ArgumentError {
      throw const FormatException('Invalid pruning rejection.');
    }
  }
}
