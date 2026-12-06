import 'package:drift/drift.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:uuid/uuid.dart';

import '../../../database/rudra_database.dart';

/// Durable Drift implementation of [EventSubmissionStore].
///
/// Accepted commands are committed as pending submissions.
/// Their eventual workflow outcomes belong to SDK processing.
///
/// The caller owns the database connection and supplies a trusted
/// submission scope. This store does not authenticate principals.
///
/// Store the Start command and its idempotency key before acknowledging the
/// receipt. Duplicate logical submission handling stays within the configured
/// owner scope.
///
/// Host persistence composition supplies the open `database` and trusted
/// `scope_id`. Use the same key for retries of the same submitted command.
///
/// Example:
/// ```dart
/// final store = DriftEventSubmissionStore(database: database, scope_id: scope_id);
/// final command = WorkflowStartEvent(
///   target_id: 'local-macos',
///   root: TargetPath('/workspace'),
/// );
/// final receipt = await store.accept(command, idempotency_key: 'start-001');
/// // returns: EventSubmissionReceipt
/// ```
final class DriftEventSubmissionStore implements EventSubmissionStore {
  /// Creates a durable submission store.
  ///
  /// [codec] supplies the event serialization configuration.
  /// When omitted, Rudra's standard workflow modules are used.
  ///
  /// [database] owns the durable submission table and its connection.
  /// [scope_id] is a trusted, nonblank submission namespace.
  /// Throws [ArgumentError] if [scope_id] is blank.
  DriftEventSubmissionStore({
    required RudraDatabase database,
    required String scope_id,
    WorkflowEventCodec? codec,
  }) : _database = database,
       _scope_id = scope_id,
       _codec = codec ?? WorkflowEventCodec.standard() {
    if (scope_id.trim().isEmpty) {
      throw ArgumentError.value(scope_id, 'scope_id');
    }
  }

  /// Generator for stable identities of accepted command submissions.
  static final Uuid _uuid = Uuid();

  /// Injected, registry-driven workflow event codec.
  final WorkflowEventCodec _codec;

  /// Database supplying the durable submission inbox.
  final RudraDatabase _database;

  /// Trusted namespace used to isolate accepted submissions.
  final String _scope_id;

  /// Durably accepts a workflow command.
  ///
  /// A matching idempotent retry returns the original receipt.
  /// A different command with the same scoped key is rejected.
  ///
  /// No workflow transitions or filesystem operations occur.
  @override
  Future<EventSubmissionReceipt> accept(
    WorkflowCommandEvent event, {
    String? idempotency_key,
  }) async {
    if (idempotency_key != null && idempotency_key.trim().isEmpty) {
      throw ArgumentError.value(idempotency_key, 'idempotency_key');
    }

    final payload_json = _codec.encode(event);
    final event_id = _uuid.v4();
    final correlation_id = _uuid.v4();

    try {
      return await _database.transaction(() async {
        final submission = WorkflowSubmissionsCompanion.insert(
          event_id: event_id,
          correlation_id: correlation_id,
          scope_id: _scope_id,
          idempotency_key: Value(idempotency_key),
          event_type: event.event_type,
          payload_json: payload_json,
          accepted_at_unix_ms: DateTime.now().toUtc().millisecondsSinceEpoch,
        );

        if (idempotency_key == null) {
          await _database
              .into(_database.workflowSubmissions)
              .insert(submission);

          return EventSubmissionReceipt(
            event_id: event_id,
            correlation_id: correlation_id,
          );
        }

        // Attempt the write first so concurrent processes
        // arbitrate through SQLite's unique constraint.
        //
        // Never use INSERT OR REPLACE: it would destroy the
        // original submission identity and processing state.
        await _database
            .into(_database.workflowSubmissions)
            .insert(submission, mode: InsertMode.insertOrIgnore);

        final existing =
            await (_database.select(_database.workflowSubmissions)..where(
                  (row) =>
                      row.scope_id.equals(_scope_id) &
                      row.idempotency_key.equals(idempotency_key),
                ))
                .getSingleOrNull();

        if (existing == null) {
          throw const EventSubmissionException(
            code: EventSubmissionErrorCode.persistence_failed,
            message: 'Submission was not persisted.',
          );
        }

        if (existing.event_type != event.event_type ||
            existing.payload_json != payload_json) {
          throw const EventSubmissionException(
            code: EventSubmissionErrorCode.idempotency_conflict,
            message: 'Idempotency key belongs to another request.',
          );
        }

        return EventSubmissionReceipt(
          event_id: existing.event_id,
          correlation_id: existing.correlation_id,
        );
      });
    } on EventSubmissionException {
      rethrow;
    } on Exception catch (error) {
      throw EventSubmissionException(
        code: EventSubmissionErrorCode.persistence_failed,
        message: 'Unable to persist workflow submission: $error',
      );
    }
  }
}
