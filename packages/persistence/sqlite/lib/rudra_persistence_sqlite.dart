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
/// The host supplies `shared_database`, the provisioned SQLite database in
/// WAL mode, and `trusted_os_user_id` from native identity resolution. The
/// caller's `execute_application` callback borrows persistence until it
/// returns.
///
/// Example:
/// ```dart
/// final persistence = RudraSqlitePersistence(
///   database_file: shared_database,
///   scope_id: trusted_os_user_id,
///   runtime: WorkflowRuntime.standard(),
///   require_existing_wal: true,
/// );
/// try {
///   await execute_application(persistence);
/// } finally {
///   await persistence.close();
/// }
/// ```
library;

export 'src/provisioning/sqlite_database_provisioner.dart'
    show SqliteDatabaseProvisioner;

export 'src/sqlite_persistence.dart';
