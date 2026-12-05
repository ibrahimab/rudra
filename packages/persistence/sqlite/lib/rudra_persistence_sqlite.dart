/// SQLite persistence implementations for Rudra.
///
/// Provides concrete Drift-backed adapters for the
/// platform-independent persistence contracts in Rudra SDK.
///
/// Each host constructs one owner-scoped context with its own SQLite
/// connection and post-commit notification channel. Separate production
/// hosts use the same machine-wide file. Schema setup and durable writes
/// coordinate through SQLite transactions.
///
/// The trusted host composes this adapter for an authorized OS user and an
/// already provisioned SQLite database in WAL mode. The supplied operation
/// borrows persistence only until it returns.
///
/// ```dart
/// import 'dart:io';
/// import 'package:rudra_persistence_sqlite/rudra_persistence_sqlite.dart';
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// Future<void> with_persistence(
///   File shared_database,
///   String trusted_os_user_id,
///   Future<void> Function(RudraSqlitePersistence) execute_application,
/// ) async {
///   final persistence = RudraSqlitePersistence(
///     database_file: shared_database,
///     scope_id: trusted_os_user_id,
///     runtime: WorkflowRuntime.standard(),
///     require_existing_wal: true,
///   ); // returns: RudraSqlitePersistence
///   try {
///     await execute_application(persistence);
///   } finally {
///     await persistence.close();
///   }
/// }
/// ```
library;

export 'src/provisioning/sqlite_database_provisioner.dart'
    show SqliteDatabaseProvisioner;

export 'src/sqlite_persistence.dart';
