import 'dart:io';

import 'package:rudra_persistence_sqlite/rudra_persistence_sqlite.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

/// Verifies independent, schema-free SQLite provisioning.
///
/// Every database is contained within a private temporary directory.
/// Tests never access production workflow persistence.
void main() {
  late Directory directory;
  late File file;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'rudra-sqlite-provisioning-',
    );

    file = File('${directory.path}/rudra.sqlite');
  });

  tearDown(() async {
    await directory.delete(recursive: true);
  });

  group('SqliteDatabaseProvisioner', () {
    test('establishes a schema-free WAL-mode database', () {
      SqliteDatabaseProvisioner.create_empty(file);

      expect(file.existsSync(), isTrue);

      final database = sqlite3.open(file.path);

      try {
        expect(
          database.select('PRAGMA journal_mode').single.values.single,
          'wal',
        );

        expect(database.select('PRAGMA user_version').single.values.single, 0);

        expect(
          database.select(
            "SELECT name FROM sqlite_schema "
            "WHERE name NOT LIKE 'sqlite_%'",
          ),
          isEmpty,
        );
      } finally {
        database.close();
      }
    });

    test('fresh provisioning leaves no auxiliary resources', () {
      SqliteDatabaseProvisioner.create_empty(file);

      for (final suffix in ['-wal', '-shm', '-journal']) {
        expect(File('${file.path}$suffix').existsSync(), isFalse);
      }
    });

    test('rejects an existing file without replacing its contents', () {
      file.writeAsStringSync('existing persistence');

      expect(
        () => SqliteDatabaseProvisioner.create_empty(file),
        throwsA(isA<FileSystemException>()),
      );

      expect(file.readAsStringSync(), 'existing persistence');
    });

    test('rejects repeated database creation', () {
      SqliteDatabaseProvisioner.create_empty(file);

      final original = file.readAsBytesSync();

      expect(
        () => SqliteDatabaseProvisioner.create_empty(file),
        throwsA(isA<FileSystemException>()),
      );

      expect(file.readAsBytesSync(), original);
    });

    test('header verification does not create resources', () {
      expect(
        () => SqliteDatabaseProvisioner.verify_wal_header(file),
        throwsA(isA<FileSystemException>()),
      );

      expect(file.existsSync(), isFalse);
    });

    test('rejects an incomplete SQLite header', () {
      file.writeAsStringSync('incomplete database');

      expect(
        () => SqliteDatabaseProvisioner.verify_wal_header(file),
        throwsA(isA<FileSystemException>()),
      );

      expect(file.readAsStringSync(), 'incomplete database');
    });

    test('rejects a non-WAL database without converting it', () {
      final database = sqlite3.open(file.path);

      try {
        database.execute(
          'CREATE TABLE retained_history (id INTEGER PRIMARY KEY)',
        );
      } finally {
        database.close();
      }

      final original = file.readAsBytesSync();

      expect(
        () => SqliteDatabaseProvisioner.verify_wal_header(file),
        throwsA(isA<FileSystemException>()),
      );

      expect(file.readAsBytesSync(), original);
    });

    test('header verification preserves existing database contents', () {
      SqliteDatabaseProvisioner.create_empty(file);

      final database = sqlite3.open(file.path);

      try {
        database.execute(
          'CREATE TABLE retained_history (id INTEGER PRIMARY KEY)',
        );

        database.execute('INSERT INTO retained_history VALUES (42)');

        database.execute('PRAGMA user_version = 5');
      } finally {
        database.close();
      }

      final original = file.readAsBytesSync();

      SqliteDatabaseProvisioner.verify_wal_header(file);

      expect(file.readAsBytesSync(), original);

      expect(File('${file.path}-wal').existsSync(), isFalse);

      expect(File('${file.path}-shm').existsSync(), isFalse);

      final reopened = sqlite3.open(file.path);

      try {
        expect(
          reopened.select('SELECT id FROM retained_history').single['id'],
          42,
        );

        expect(reopened.select('PRAGMA user_version').single.values.single, 5);
      } finally {
        reopened.close();
      }
    });

    test('header inspection preserves existing WAL and SHM files', () {
      SqliteDatabaseProvisioner.create_empty(file);

      final database = sqlite3.open(file.path);

      try {
        database.execute('PRAGMA wal_autocheckpoint = 0');

        database.execute(
          'CREATE TABLE retained_history (id INTEGER PRIMARY KEY)',
        );

        database.execute('INSERT INTO retained_history VALUES (42)');

        final wal = File('${file.path}-wal');
        final shm = File('${file.path}-shm');

        final original_database = file.readAsBytesSync();
        final original_wal = wal.readAsBytesSync();
        final original_shm = shm.readAsBytesSync();

        SqliteDatabaseProvisioner.verify_wal_header(file);

        expect(file.readAsBytesSync(), original_database);
        expect(wal.readAsBytesSync(), original_wal);
        expect(shm.readAsBytesSync(), original_shm);
      } finally {
        database.close();
      }
    });
  });
}
