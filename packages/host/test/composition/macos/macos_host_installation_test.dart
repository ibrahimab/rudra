import 'dart:io';

import 'package:rudra_host/rudra_host.dart';
import 'package:rudra_host/src/composition/macos/macos_host_installer.dart';
import 'package:rudra_host/src/ownership/macos/macos_coordinated_host_ownership_provider.dart';
import 'package:rudra_host/src/ownership/macos/macos_installation_ownership.dart';
import 'package:rudra_host/src/storage/macos/macos_authorized_group.dart';
import 'package:rudra_host/src/storage/macos/macos_storage_validation.dart';
import 'package:rudra_persistence_sqlite/rudra_persistence_sqlite.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

/// Verifies complete native installation composition.
///
/// Uses actual isolated filesystem resources, native coordination
/// and SQLite provisioning with substituted Directory Services.
///
/// Synthetic bundle artifacts are never executed. No production
/// directories or operating-system groups are modified.
void main() {
  late Directory directory;
  late Directory source;
  late MacOsStorageValidation validation;
  late MacOsInstallationOwnership ownership;
  late _DirectoryServices services;
  late HostInstallation installation;
  late Future<void> Function() retire_login;

  late String user_runtime;
  late String bundle_directory;

  group('macOS host installation composition', () {
    setUp(() async {
      final fixture = await Directory.systemTemp.createTemp(
        'rudra-native-installation-',
      );

      directory = Directory(await fixture.resolveSymbolicLinks());

      final native = DarwinLStat().inspect(directory.path);

      services = _DirectoryServices(
        user: (name: 'fixture-user', uid: native.uid, primary_gid: native.gid),
      );

      validation = MacOsStorageValidation(
        data_directory: '${directory.path}/Rudra',
        administrator_uid: native.uid,
      );

      ownership = MacOsInstallationOwnership(
        lock_path: '${directory.path}/installation.lock',
        administrator_uid: native.uid,
      );

      user_runtime = '${validation.runtime_directory}/${native.uid}';

      bundle_directory = '${directory.path}/${MacOsResourceLayout.bundle_name}';

      source = Directory('${directory.path}/source');

      final executable = File('${source.path}/Contents/MacOS/rudra');

      final library = File('${source.path}/Contents/lib/libsqlite3.dylib');

      await executable.create(recursive: true);
      await library.create(recursive: true);
      await File('${source.path}/Contents/Info.plist')
          .writeAsString(MacOsResourceLayout.info_plist);
      final agent = await File(
        '${source.path}/${MacOsResourceLayout.login_agent_path}',
      ).create(recursive: true);
      await agent.writeAsString(MacOsResourceLayout.login_agent_plist);

      await executable.writeAsBytes([1, 2, 3, 4]);
      await library.writeAsBytes([5, 6, 7, 8]);

      await _chmod('0755', source.path);

      for (final entry in source.listSync(
        recursive: true,
        followLinks: false,
      )) {
        await _chmod(entry is Directory ? '0755' : '0644', entry.path);
      }

      await _chmod('0755', executable.path);

      retire_login = () async {};
      installation = await compose_macos_host_installation(
        username: services.user.name,
        bundle_directory: source.path,
        directory_services: services,
        validation: validation,
        ownership: ownership,
        administrator_gid: native.gid,
        retire_login: () => retire_login(),
        verify_signature: (_) async {},
      );
    });

    tearDown(() async {
      await directory.delete(recursive: true);
    });

    test('composition and planning do not provision resources', () async {
      final plan = await installation.plan();

      expect(plan.can_execute, isTrue);
      expect(plan.is_satisfied, isFalse);

      expect(services.mutations, isEmpty);
      expect(services.group, isNull);

      expect(await ownership.is_provisioned(), isFalse);

      expect(Directory(validation.data_directory).existsSync(), isFalse);

      expect(Directory(bundle_directory).existsSync(), isFalse);
    });

    test('registers all seven native responsibilities', () async {
      final plan = await installation.plan();

      final ids = plan.entries.map((entry) => entry.step_id).toList();

      expect(
        ids,
        unorderedEquals([
          'storage.authorized_group',
          'storage.group_membership',
          'storage.shared_directory',
          'storage.shared_database',
          'storage.runtime_parent',
          'runtime.user_directory',
          'executable.bundle',
        ]),
      );

      expect(
        ids.indexOf('storage.authorized_group'),
        lessThan(ids.indexOf('storage.group_membership')),
      );

      expect(
        ids.indexOf('storage.shared_directory'),
        lessThan(ids.indexOf('storage.shared_database')),
      );

      expect(
        ids.indexOf('storage.runtime_parent'),
        lessThan(ids.indexOf('runtime.user_directory')),
      );

      expect(
        ids.indexOf('storage.group_membership'),
        lessThan(ids.indexOf('runtime.user_directory')),
      );
    });

    test('provisions every native installation resource', () async {
      final result = await installation.install();

      expect(
        result.is_successful,
        isTrue,
        reason: result.entries
            .map((entry) => '${entry.description}: ${entry.error}')
            .join('\n'),
      );

      expect(
        result.entries.map((entry) => entry.status),
        everyElement(HostInstallStepStatus.applied),
      );

      expect(await ownership.is_provisioned(), isTrue);

      expect(services.mutations, ['create_group', 'add_member']);

      final gid = services.group!.gid;

      expect(await validation.has_data_directory(gid), isTrue);

      expect(await validation.has_runtime_parent(gid), isTrue);

      expect(await validation.has_database(gid), isTrue);

      SqliteDatabaseProvisioner.verify_wal_header(
        File(validation.database_path),
      );

      await MacOsRuntimeValidation.require_directory(
        path: user_runtime,
        uid: services.user.uid,
      );

      expect(File('$bundle_directory/Contents/MacOS/rudra').readAsBytesSync(), [
        1,
        2,
        3,
        4,
      ]);

      expect(
        File('$bundle_directory/Contents/lib/libsqlite3.dylib')
            .readAsBytesSync(),
        [5, 6, 7, 8],
      );

      expect((await installation.verify()).is_satisfied, isTrue);
    });

    test('repeated installation does not replace existing resources', () async {
      expect((await installation.install()).is_successful, isTrue);

      final database = DarwinLStat().inspect(validation.database_path);

      final runtime = DarwinLStat().inspect(user_runtime);

      final executable = DarwinLStat().inspect(
        '$bundle_directory/Contents/MacOS/rudra',
      );

      services.mutations.clear();

      final result = await installation.install();

      expect(result.is_successful, isTrue);

      expect(
        result.entries.map((entry) => entry.status),
        everyElement(HostInstallStepStatus.unchanged),
      );

      expect(services.mutations, isEmpty);

      expect(
        DarwinLStat().inspect(validation.database_path).inode,
        database.inode,
      );

      expect(DarwinLStat().inspect(user_runtime).inode, runtime.inode);

      expect(
        DarwinLStat().inspect('$bundle_directory/Contents/MacOS/rudra').inode,
        executable.inode,
      );
    });

    test('blocked preflight prevents managed resource mutation', () async {
      await File('${source.path}/Contents/lib/libsqlite3.dylib').delete();

      final result = await installation.install();

      expect(result.is_successful, isFalse);
      expect(services.mutations, isEmpty);
      expect(services.group, isNull);

      expect(Directory(validation.data_directory).existsSync(), isFalse);

      expect(Directory(bundle_directory).existsSync(), isFalse);

      // Explicit mutation may bootstrap coordination before
      // managed-resource preflight. The lock remains persistent.
      expect(await ownership.is_provisioned(), isTrue);

      final lease = await ownership.acquire_installer();
      await lease.release();
    });

    test('existing installer ownership rejects another installer', () async {
      final lease = await ownership.acquire_installer();

      try {
        await expectLater(
          installation.install(),
          throwsA(isA<HostInstallationBusyException>()),
        );

        expect(services.mutations, isEmpty);

        expect(Directory(validation.data_directory).existsSync(), isFalse);
      } finally {
        await lease.release();
      }
    });

    test('coordinated host ownership excludes installation mutation', () async {
      expect((await installation.install()).is_successful, isTrue);

      final provider = MacOsCoordinatedHostOwnershipProvider(
        installation_ownership: ownership,
        user_ownership: MacOsHostOwnershipProvider(
          runtime_directory: user_runtime,
        ),
      );

      final lease = await provider.acquire();

      try {
        await expectLater(
          installation.install(),
          throwsA(isA<HostInstallationBusyException>()),
        );

        await expectLater(
          installation.uninstall(),
          throwsA(isA<HostInstallationBusyException>()),
        );
      } finally {
        await lease.release();
      }

      expect((await installation.uninstall()).is_successful, isTrue);
    });

    test('installer ownership prevents per-user host lock creation', () async {
      expect((await installation.install()).is_successful, isTrue);

      final provider = MacOsCoordinatedHostOwnershipProvider(
        installation_ownership: ownership,
        user_ownership: MacOsHostOwnershipProvider(
          runtime_directory: user_runtime,
        ),
      );

      final lease = await ownership.acquire_installer();

      try {
        await expectLater(
          provider.acquire(),
          throwsA(isA<HostInstallationBusyException>()),
        );

        expect(
          File('$user_runtime/${MacOsResourceLayout.lock_name}').existsSync(),
          isFalse,
        );
      } finally {
        await lease.release();
      }
    });

    test('uninstallation retains all shared resources', () async {
      expect((await installation.install()).is_successful, isTrue);

      final database = File(validation.database_path);

      final original = database.readAsBytesSync();

      final result = await installation.uninstall();

      expect(result.is_successful, isTrue);

      expect(Directory(user_runtime).existsSync(), isFalse);

      expect(Directory(validation.runtime_directory).existsSync(), isTrue);

      expect(Directory(bundle_directory).existsSync(), isTrue);

      expect(database.readAsBytesSync(), original);
      expect(services.group, isNotNull);
      expect(services.authorized, isTrue);
      expect(await ownership.is_provisioned(), isTrue);

      final plan = await installation.plan(
        operation: HostInstallOperation.uninstall,
      );

      expect(plan.is_satisfied, isTrue);
    });

    test(
      'unconfirmed login removal preserves private and shared resources',
      () async {
        expect((await installation.install()).is_successful, isTrue);
        final database = File(validation.database_path);
        final original = database.readAsBytesSync();
        retire_login = () async {
          await expectLater(
            ownership.acquire_host(),
            throwsA(isA<HostInstallationBusyException>()),
          );
          throw StateError('The native registration is still present.');
        };

        await expectLater(installation.uninstall(), throwsStateError);

        expect(Directory(user_runtime).existsSync(), isTrue);
        expect(database.readAsBytesSync(), original);
      },
    );

    test('verification does not establish missing coordination', () async {
      expect((await installation.install()).is_successful, isTrue);

      // Simulate external removal in an isolated offline fixture.
      // Production coordination files must never be removed this way.
      await File(ownership.lock_path).delete();

      await expectLater(installation.verify(), throwsStateError);

      expect(File(ownership.lock_path).existsSync(), isFalse);
    });
  }, skip: !Platform.isMacOS || macos_effective_uid() == 0);
}

/// Assigns native [mode] to the isolated resource at [path].
///
/// Fails the test if the native operation is unsuccessful.
Future<void> _chmod(String mode, String path) async {
  final result = await Process.run('/bin/chmod', [mode, path]);

  expect(result.exitCode, 0, reason: result.stderr.toString());
}

/// Supplies isolated Directory Services identities for complete composition.
///
/// Real operating-system groups and accounts are never modified.
final class _DirectoryServices implements DarwinDirectoryServices {
  /// Creates a fixture for the supplied intended [user].
  _DirectoryServices({required this.user});

  /// Explicitly resolved intended native user.
  final DarwinUserIdentity user;

  /// Current synthetic authorization group.
  DarwinGroupIdentity? group;

  /// Whether the intended user is authorized.
  bool authorized = false;

  /// Records native group mutation intentions.
  final mutations = <String>[];

  /// Resolves the isolated intended [username].
  @override
  Future<DarwinUserIdentity> resolve_user(String username) async {
    if (username != user.name) {
      throw const DarwinDirectoryServicesException('Unknown fixture user.');
    }

    return user;
  }

  /// Resolves the synthetic local group identified by [name].
  @override
  Future<DarwinGroupIdentity?> resolve_group(String name) async {
    return name == group?.name ? group : null;
  }

  /// Returns the isolated user's current group memberships.
  @override
  Future<Set<int>> group_ids(String username) async {
    return {if (authorized && group != null) group!.gid};
  }

  /// Establishes a synthetic group using the fixture's native GID.
  @override
  Future<void> create_group({
    required String name,
    required String real_name,
  }) async {
    mutations.add('create_group');

    expect(name, MacOsAuthorizedGroup.name);
    expect(real_name, MacOsAuthorizedGroup.real_name);

    group = (name: name, gid: user.primary_gid, real_name: real_name);
  }

  /// Records authorization of the intended synthetic identity.
  @override
  Future<void> add_member({
    required DarwinGroupIdentity group,
    required DarwinUserIdentity user,
  }) async {
    expect(group, this.group);
    expect(user, this.user);

    mutations.add('add_member');
    authorized = true;
  }
}
