import 'package:rudra_communication/rudra_communication.dart';
import 'package:rudra_events/rudra_events.dart';

import '../client/client_connection.dart';
import '../messaging/application_request_context.dart';
import '../messaging/application_request_handler_module.dart';
import 'prune_models.dart';
import 'prune_record_codec.dart';

part 'prune_messaging.dart';

/// Connected access to reusable direct regular-file pruning.
///
/// A caller must present the complete [PruneReview] and obtain explicit
/// confirmation before calling [confirm]. The authoritative host owns all
/// verification, authorization, mutation and durable outcome recording.
///
/// Example:
/// ```dart
/// // sdk is connected and selection contains only explicitly marked entries.
/// final review = await sdk.pruning.review(selection);
/// // Present every file in review.selection before asking for confirmation.
/// await sdk.pruning.cancel(review.id);
/// ```
final class PruneService {
  /// Borrows the SDK's authenticated [connection] and optional [events] for confirmed results.
  PruneService({required ClientConnection connection, EventPublishers? events})
    : _connection = connection,
      _executions = events?.publisher<PruneExecution>(),
      _reviews = events?.publisher<PruneReview>();

  final EventPublisher<PruneExecution>? _executions;
  final EventPublisher<PruneReview>? _reviews;

  /// Authenticated connection owned by the SDK facade.
  final ClientConnection _connection;

  /// Reviews every candidate in [selection] on the authoritative target.
  ///
  /// Throws [PruneRequestException] for an expected admission rejection.
  /// Connection and remote execution failures propagate.
  Future<PruneReview> review(PruneSelection selection) async {
    final review = (await _send(_PruneAction.review, selection)).review!;
    _reviews?.publish(review);
    return review;
  }

  /// Revokes unconsumed review [id] in the current authenticated session.
  Future<void> cancel(String id) async {
    await _send(_PruneAction.cancel, id);
  }

  /// Sends explicit confirmation of exactly the previously presented [id].
  ///
  /// Returns durable outcomes. Expected host rejections throw
  /// [PruneRequestException]. A communication or persistence failure can leave
  /// the outcome uncertain. Read [id] to reconcile. Never repeat confirmation.
  Future<PruneExecution> confirm(String id) async {
    final execution = (await _send(_PruneAction.confirm, id)).execution!;
    _executions?.publish(execution);
    return execution;
  }

  /// Reads or reconciles a recorded execution [id] for the authenticated owner.
  ///
  /// Returns null if no durable authorization was recorded. Reading never
  /// performs or retries a removal.
  Future<PruneExecution?> read(String id) async =>
      (await _send(_PruneAction.read, id)).execution;

  /// Sends a single connected request and translates typed rejections.
  Future<_PruneResponse> _send(_PruneAction action, Object argument) async {
    final result = await _connection.request(_PruneRequest(action, argument));
    if (result.rejection case final rejection?)
      throw PruneRequestException(rejection);
    return result;
  }
}
