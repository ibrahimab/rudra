import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

/// Provisions schema-free SQLite databases for explicit installation.
///
/// Does not initialize Rudra's application schema, migrate existing
/// databases or create workflow history.
///
/// Existing databases may be inspected without establishing a
/// SQLite connection.
///
/// Example:
/// ```dart
/// import 'dart:io';
///
/// import 'package:rudra_persistence_sqlite/rudra_persistence_sqlite.dart';
///
/// void main() {
///   final database = File('/private/installation/rudra.sqlite'); // returns: File
///
///   SqliteDatabaseProvisioner.create_empty(database);
///   SqliteDatabaseProvisioner.verify_wal_header(database);
/// }
/// ```
abstract final class SqliteDatabaseProvisioner {
  /// Number of bytes in the SQLite database file header.
  static const _header_size = 100;

  /// Required SQLite file identification signature.
  static const _signature = 'SQLite format 3\u0000';

  /// Offset of the SQLite file format write version.
  static const _write_version_offset = 18;

  /// Offset of the SQLite file format read version.
  static const _read_version_offset = 19;

  /// File format version identifying WAL-mode databases.
  static const _wal_version = 2;

  /// Creates a new schema-free WAL-mode [database_file].
  ///
  /// The caller must supply a location inside a private, trusted
  /// staging directory on a filesystem supporting SQLite WAL mode.
  ///
  /// Existing filesystem entries are never replaced.
  ///
  /// SQLite owns initialization of its native file format.
  /// The connection is closed before this operation completes.
  ///
  /// Throws [FileSystemException] or a native SQLite exception
  /// when creation or verification fails.
  ///
  /// A failed operation may leave a partially initialized staging
  /// file. Cleanup remains the responsibility of the staging owner.
  static void create_empty(File database_file) {
    // Establish exclusive ownership of a new filesystem entry
    // before permitting SQLite to initialize its contents.
    database_file.createSync(exclusive: true);

    final database = sqlite3.open(database_file.path, mode: OpenMode.readWrite);

    try {
      final mode = database
          .select('PRAGMA journal_mode = WAL')
          .single
          .values
          .single;

      if (mode != 'wal') {
        throw FileSystemException(
          'Unable to establish SQLite WAL mode.',
          database_file.path,
        );
      }
    } finally {
      database.close();
    }

    verify_wal_header(database_file);

    // The newly provisioned database must be independently usable
    // without unpublished SQLite auxiliary resources.
    for (final suffix in ['-wal', '-shm', '-journal']) {
      final path = '${database_file.path}$suffix';

      if (FileSystemEntity.typeSync(path, followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw FileSystemException(
          'Unexpected SQLite provisioning auxiliary resource.',
          path,
        );
      }
    }
  }

  /// Verifies the persisted WAL-format header of [database_file].
  ///
  /// Reads the SQLite file header without opening a SQLite
  /// connection or modifying database contents.
  ///
  /// The caller must establish that the supplied file is safe
  /// to inspect, including applicable filesystem ownership and
  /// symbolic-link validation.
  ///
  /// Throws [FileSystemException] for an unreadable, incomplete
  /// or incompatible database header.
  ///
  /// This operation does not establish database integrity,
  /// application schema compatibility or WAL recovery validity.
  static void verify_wal_header(File database_file) {
    final file = database_file.openSync(mode: FileMode.read);

    try {
      final header = file.readSync(_header_size);

      if (header.length != _header_size) {
        throw FileSystemException(
          'Incomplete SQLite database header.',
          database_file.path,
        );
      }

      final signature = String.fromCharCodes(header.take(_signature.length));

      if (signature != _signature) {
        throw FileSystemException(
          'Invalid SQLite database signature.',
          database_file.path,
        );
      }

      if (header[_write_version_offset] != _wal_version ||
          header[_read_version_offset] != _wal_version) {
        throw FileSystemException(
          'Rudra requires a provisioned WAL-mode SQLite database.',
          database_file.path,
        );
      }
    } finally {
      file.closeSync();
    }
  }
}
