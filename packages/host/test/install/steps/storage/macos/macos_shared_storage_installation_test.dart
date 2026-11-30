import 'dart:io';

import 'package:rudra_host/src/install/steps/storage/macos/macos_authorized_group_install_step.dart';
import 'package:rudra_host/src/install/steps/storage/macos/macos_shared_storage_install_steps.dart';
import 'package:rudra_host/src/install/steps/storage/macos/macos_shared_storage_provisioner.dart';
import 'package:rudra_host/src/storage/macos/macos_storage_validation.dart';
import 'package:rudra_persistence_sqlite/rudra_persistence_sqlite.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

/// Verifies actual native shared storage provisioning.
///
/// Tests use isolated canonical temporary directories and the current
/// process identity. No production groups or resources are modified.
void main() {
  late Directory directory;
  late MacOsStorageValidation validation;
  late MacOsSharedStorageProvisioner provisioner;
  late HostInstaller installer;

  late int uid;
  late int gid;

  int? authorized_gid;

  group('macOS shared storage installation', () {
    setUp(() async {
      final fixture = await Directory.systemTemp.createTemp(
        'rudra-shared-installation-',
      );

      directory = Directory(await fixture.resolveSymbolicLinks());

      final metadata = DarwinLStat().inspect(directory.path);

      uid = metadata.uid;
      gid = metadata.gid;

      authorized_gid = gid;

      validation = MacOsStorageValidation(
        data_directory: '${directory.path}/Rudra',
        administrator_uid: uid,
      );

      provisioner = MacOsSharedStorageProvisioner(
        validation: validation,
        resolve_group_id: () async => authorized_gid,
      );

      installer = _create_installer(provisioner);
    });

    tearDown(() async {
      await directory.delete(recursive: true);
    });

    test('construction and planning do not create storage', () async {
      final plan = await installer.plan();

      expect(plan.can_execute, isTrue);
      expect(plan.is_satisfied, isFalse);

      expect(Directory(validation.data_directory).existsSync(), isFalse);
    });

    test('missing future prerequisites permit initial inspection', () async {
      authorized_gid = null;

      for (final resource in MacOsSharedStorageResource.values) {
        expect(await provisioner.is_satisfied(resource), isFalse);
      }

      expect(Directory(validation.data_directory).existsSync(), isFalse);
    });

    test('missing authorization blocks actual resource creation', () async {
      authorized_gid = null;

      await expectLater(
        provisioner.install(MacOsSharedStorageResource.data_directory),
        throwsA(isA<FileSystemException>()),
      );

      expect(Directory(validation.data_directory).existsSync(), isFalse);
    });

    test('dependent resources require established shared storage', () async {
      for (final resource in [
        MacOsSharedStorageResource.database,
        MacOsSharedStorageResource.runtime_parent,
      ]) {
        await expectLater(
          provisioner.install(resource),
          throwsA(isA<FileSystemException>()),
        );
      }

      expect(Directory(validation.data_directory).existsSync(), isFalse);
    });

    test('provisions all shared resources with exact permissions', () async {
      final result = await installer.install();

      expect(result.is_successful, isTrue);

      final native = DarwinLStat();

      final data = native.inspect(validation.data_directory);
      final runtime = native.inspect(validation.runtime_directory);
      final database = native.inspect(validation.database_path);

      expect(data.uid, uid);
      expect(data.gid, gid);
      expect(data.permissions, MacOsStorageValidation.data_permissions);

      expect(runtime.uid, uid);
      expect(runtime.gid, gid);
      expect(runtime.permissions, MacOsStorageValidation.runtime_permissions);

      expect(database.uid, uid);
      expect(database.gid, gid);
      expect(database.permissions, MacOsStorageValidation.database_permissions);

      expect(database.links, 1);

      SqliteDatabaseProvisioner.verify_wal_header(
        File(validation.database_path),
      );

      expect((await installer.verify()).is_satisfied, isTrue);

      expect(
        Directory(validation.data_directory)
            .listSync()
            .map((entry) => entry.path),
        unorderedEquals([
          validation.runtime_directory,
          validation.database_path,
        ]),
      );
    });

    test('repeated installation preserves database identity', () async {
      expect((await installer.install()).is_successful, isTrue);

      final database = File(validation.database_path);
      final original = DarwinLStat().inspect(database.path);
      final original_bytes = database.readAsBytesSync();

      final repeated = await installer.install();

      expect(repeated.is_successful, isTrue);

      expect(
        repeated.entries.map((entry) => entry.status),
        everyElement(HostInstallStepStatus.unchanged),
      );

      final current = DarwinLStat().inspect(database.path);

      expect(current.inode, original.inode);
      expect(current.device_id, original.device_id);
      expect(database.readAsBytesSync(), original_bytes);
    });

    test('rejects an independently mismatched authorized group', () async {
      expect((await installer.install()).is_successful, isTrue);

      authorized_gid = gid + 1;

      final plan = await installer.plan();

      expect(plan.can_execute, isFalse);
      expect(DarwinLStat().inspect(validation.data_directory).gid, gid);
    });

    test('unsafe existing directory permissions are not repaired', () async {
      await Directory(validation.data_directory).create();

      await _chmod('0700', validation.data_directory);

      final result = await installer.install();

      expect(result.is_successful, isFalse);

      expect(
        DarwinLStat().inspect(validation.data_directory).permissions,
        DarwinMode.owner_read_write | DarwinMode.owner_execute,
      );

      expect(File(validation.database_path).existsSync(), isFalse);
    });

    test('rejects symbolic storage roots without modifying targets', () async {
      final unrelated = Directory('${directory.path}/unrelated');

      await unrelated.create();

      final evidence = File('${unrelated.path}/evidence');

      await evidence.writeAsString('unchanged');

      await Link(validation.data_directory).create(unrelated.path);

      final result = await installer.install();

      expect(result.is_successful, isFalse);
      expect(await evidence.readAsString(), 'unchanged');

      expect(File('${unrelated.path}/rudra.sqlite').existsSync(), isFalse);
    });

    test('rejects database hard links without repairing them', () async {
      expect((await installer.install()).is_successful, isTrue);

      final result = await Process.run('/bin/ln', [
        validation.database_path,
        '${directory.path}/retained-link',
      ]);

      expect(result.exitCode, 0);

      expect((await installer.plan()).can_execute, isFalse);

      expect(DarwinLStat().inspect(validation.database_path).links, 2);
    });

    test('rejects database ACLs without removing them', () async {
      expect((await installer.install()).is_successful, isTrue);

      final result = await Process.run('/bin/chmod', [
        '+a',
        'everyone allow read',
        validation.database_path,
      ]);

      expect(result.exitCode, 0);

      expect((await installer.plan()).can_execute, isFalse);

      expect(
        DarwinLStat()
            .inspect_security(validation.database_path)
            .has_extended_acl,
        isTrue,
      );
    });

    test('rejects orphaned SQLite auxiliary resources', () async {
      await provisioner.install(MacOsSharedStorageResource.data_directory);

      final wal = File('${validation.database_path}-wal');

      await wal.writeAsString('retained recovery evidence');
      await _chmod('0660', wal.path);

      final result = await installer.install();

      expect(result.is_successful, isFalse);

      expect(File(validation.database_path).existsSync(), isFalse);

      expect(await wal.readAsString(), 'retained recovery evidence');
    });

    test('rejects incompatible existing database contents', () async {
      await provisioner.install(MacOsSharedStorageResource.data_directory);

      final database = File(validation.database_path);

      await database.writeAsString('existing unrelated database');
      await _chmod('0660', database.path);

      final result = await installer.install();

      expect(result.is_successful, isFalse);

      expect(await database.readAsString(), 'existing unrelated database');
    });

    test('database preparation failure retains established storage', () async {
      final failing = MacOsSharedStorageProvisioner(
        validation: validation,
        resolve_group_id: () async => gid,
        prepare_database: (database) {
          database.writeAsStringSync('partial preparation');

          throw FileSystemException(
            'Synthetic database preparation failure.',
            database.path,
          );
        },
      );

      final result = await _create_installer(failing).install();

      expect(result.is_successful, isFalse);

      expect(
        result.entries
            .firstWhere(
              (entry) =>
                  entry.step_id == MacOsSharedDatabaseInstallStep.step_id,
            )
            .status,
        HostInstallStepStatus.failed,
      );

      expect(await validation.has_data_directory(gid), isTrue);

      expect(File(validation.database_path).existsSync(), isFalse);

      expect(
        Directory(validation.data_directory)
            .listSync()
            .where((entry) => entry.path.contains('.rudra-install-')),
        isEmpty,
      );
    });

    test('database publication never replaces an intervening entry', () async {
      final competing = MacOsSharedStorageProvisioner(
        validation: validation,
        resolve_group_id: () async => gid,
        prepare_database: (database) {
          SqliteDatabaseProvisioner.create_empty(database);

          // Simulate an unexpected destination appearing after
          // initial inspection and before database publication.
          File(validation.database_path)
              .writeAsStringSync('intervening database');
        },
      );

      final result = await _create_installer(competing).install();

      expect(result.is_successful, isFalse);

      expect(
        File(validation.database_path).readAsStringSync(),
        'intervening database',
      );
    });

    test('uninstallation retains shared storage and recovery files', () async {
      expect((await installer.install()).is_successful, isTrue);

      final database = File(validation.database_path);
      final original = database.readAsBytesSync();
      final wal = File('${database.path}-wal');
      final shm = File('${database.path}-shm');

      await wal.writeAsString('retained WAL evidence');
      await shm.writeAsString('retained SHM evidence');

      await _chmod('0660', wal.path);
      await _chmod('0660', shm.path);

      final result = await installer.uninstall();

      expect(result.is_successful, isTrue);

      expect(
        result.entries.map((entry) => entry.status),
        everyElement(HostInstallStepStatus.unchanged),
      );

      expect(database.readAsBytesSync(), original);
      expect(await wal.readAsString(), 'retained WAL evidence');
      expect(await shm.readAsString(), 'retained SHM evidence');

      expect(Directory(validation.runtime_directory).existsSync(), isTrue);

      expect(Directory(validation.data_directory).existsSync(), isTrue);
    });

    test('rejects an unsafe ancestor without modifying it', () async {
      await _chmod('0777', directory.path);

      try {
        final result = await installer.install();

        expect(result.is_successful, isFalse);

        expect(Directory(validation.data_directory).existsSync(), isFalse);
      } finally {
        await _chmod('0700', directory.path);
      }
    });
  }, skip: !Platform.isMacOS);
}

/// Composes shared storage contributions using [provisioner].
///
/// Supplies the steps in a deliberately different order to exercise
/// portable prerequisite ordering.
HostInstaller _create_installer(MacOsSharedStorageProvisioner provisioner) {
  return HostInstaller(
    steps: [
      MacOsSharedDatabaseInstallStep(provisioner: provisioner),
      MacOsRuntimeParentInstallStep(provisioner: provisioner),
      MacOsSharedDirectoryInstallStep(provisioner: provisioner),
      const _EstablishedGroupStep(),
    ],
  );
}

/// Assigns native [mode] to an isolated test resource at [path].
///
/// Fails the test when the permission operation is unsuccessful.
Future<void> _chmod(String mode, String path) async {
  final result = await Process.run('/bin/chmod', [mode, path]);

  expect(result.exitCode, 0, reason: result.stderr.toString());
}

/// Represents an already established group for isolated storage testing.
///
/// Actual group administration is tested independently within its
/// owning feature. This contribution performs no native mutations.
final class _EstablishedGroupStep implements HostInstallStep {
  /// Creates an inactive established-group contribution.
  const _EstablishedGroupStep();

  /// Identifies the prerequisite group responsibility.
  @override
  String get id => MacOsAuthorizedGroupInstallStep.step_id;

  /// The synthetic established group has no prerequisites.
  @override
  Set<String> get prerequisites => const {};

  /// Reports that the group prerequisite is satisfied.
  @override
  Future<HostInstallInspection> inspect(HostInstallOperation operation) async {
    return const HostInstallInspection(
      disposition: HostInstallDisposition.satisfied,
      description: 'Isolated group prerequisite is established.',
    );
  }

  /// Performs no native group mutation.
  @override
  Future<void> install() async {}

  /// Retains the synthetic authorization prerequisite.
  @override
  Future<void> uninstall() async {}
}
