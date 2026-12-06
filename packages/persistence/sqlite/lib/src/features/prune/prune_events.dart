import 'package:drift/drift.dart';

/// Append-only pruning revisions for the trusted host owner.
///
/// The first revision binds explicit authorization to its complete review.
/// Subsequent revisions fix the known state of each operation. Finished
/// execution and uncertainty are independent.
///
/// Example:
/// ```dart
/// // database is the host's open RudraDatabase and owner is its trusted scope.
/// final query = database.select(database.pruneEvents)
///   ..where((row) => row.scope_id.equals(owner));
/// final events = await query.get();
/// ```
class PruneEvents extends Table {
  /// Trusted persistence scope, resolved by host composition.
  TextColumn get scope_id => text()();

  /// Stable host-generated review and execution identity.
  TextColumn get execution_id => text()();

  /// Monotonically increasing zero-based revision within this execution.
  IntColumn get revision => integer()();

  /// Whether this revision ends execution or recovery.
  BoolColumn get finished => boolean()();

  /// Version-one JSON record containing the review and known file outcomes.
  TextColumn get payload => text()();

  /// Allows one committed revision at each position for this trusted owner.
  @override
  Set<Column> get primaryKey => {scope_id, execution_id, revision};

  /// Uses SQLite's strict column type enforcement.
  @override
  bool get isStrict => true;
}
