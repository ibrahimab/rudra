import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:rudra_sdk/rudra_sdk.dart';

import '../../database/rudra_database.dart';

/// Stores pruning revisions on the host's existing durable SQLite connection.
///
/// Reads are scoped to the trusted owner and do not initialize absent storage.
/// A transaction verifies sequence and terminal state before every append.
///
/// Example:
/// ```dart
/// // database and file come from the trusted host persistence context.
/// final journal = DriftPruneJournal(database, file, 'trusted-owner');
/// final unfinished = await journal.unfinished();
/// assert(unfinished.every((execution) => !execution.finished));
/// ```
final class DriftPruneJournal implements PruneJournal {
  /// Borrows [_database] and [_file] and binds queries to [_scope_id].
  const DriftPruneJournal(this._database, this._file, this._scope_id);

  /// Shared host-owned SQLite connection.
  final RudraDatabase _database;

  /// SQLite path used to guard reads against initialization.
  final File _file;

  /// Trusted operating-system owner scope.
  final String _scope_id;

  /// Stable codec for the table's first payload format.
  static const _codec = PruneRecordCodec();

  /// Transactionally appends the next legal [execution] revision.
  ///
  /// Throws [StateError] for an already recorded or terminal execution.
  @override
  Future<void> append(PruneExecution execution) =>
      _database.transaction(() async {
        final id = execution.review.id;
        final previous = await _latest(id);
        if (previous?.finished == true ||
            execution.revision != (previous?.revision ?? -1) + 1) {
          throw StateError('Invalid append to pruning execution $id.');
        }
        await _database
            .into(_database.pruneEvents)
            .insert(
              PruneEventsCompanion.insert(
                scope_id: _scope_id,
                execution_id: id,
                revision: execution.revision,
                finished: execution.finished,
                payload: jsonEncode(_codec.encode(execution)),
              ),
            );
      });

  /// Returns the trusted owner's latest committed execution for [id].
  @override
  Future<PruneExecution?> read(String id) async {
    if (!await _file.exists()) return null;
    final row = await _latest(id);
    return row == null ? null : _decode(row);
  }

  /// Reads one latest revision for each interrupted execution for this owner.
  @override
  Future<List<PruneExecution>> unfinished() async {
    if (!await _file.exists()) return const [];
    final rows = await _database
        .customSelect(
          '''
      SELECT event.* FROM prune_events AS event
      WHERE event.scope_id = ? AND event.finished = 0
        AND NOT EXISTS (
          SELECT 1 FROM prune_events AS later
          WHERE later.scope_id = event.scope_id
            AND later.execution_id = event.execution_id
            AND later.revision > event.revision
        )
      ORDER BY event.execution_id
    ''',
          variables: [Variable(_scope_id)],
          readsFrom: {_database.pruneEvents},
        )
        .get();
    return Future.wait(
      rows.map((row) async {
        final event = await _database.pruneEvents.map(row.data);
        return _decode(event);
      }),
    );
  }

  /// Reads the latest event under the trusted scope, including on write lanes.
  Future<PruneEvent?> _latest(String id) =>
      (_database.select(_database.pruneEvents)
            ..where(
              (row) =>
                  row.scope_id.equals(_scope_id) & row.execution_id.equals(id),
            )
            ..orderBy([(row) => OrderingTerm.desc(row.revision)])
            ..limit(1))
          .getSingleOrNull();

  /// Validates the stored record's identity and state against its index.
  PruneExecution _decode(PruneEvent event) {
    final execution = _codec.decode(jsonDecode(event.payload));
    if (execution.review.id != event.execution_id ||
        execution.revision != event.revision ||
        execution.finished != event.finished) {
      throw StateError('Inconsistent durable pruning record.');
    }
    return execution;
  }
}
