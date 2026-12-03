import 'dart:io';

import 'package:rudra_host/rudra_host.dart';
import 'package:rudra_host/src/composition/macos/macos_host_installer.dart';
import 'package:rudra_host/src/ownership/macos/macos_coordinated_host_ownership_provider.dart';
import 'package:rudra_host/src/ownership/macos/macos_installation_ownership.dart';
import 'package:rudra_host/src/storage/macos/macos_authorized_group.dart';
import 'package:rudra_host/src/storage/macos/macos_storage_validation.dart';
import 'package:rudra_host/src/plugins/service/macos/login/macos_login_integration.dart';
import 'package:rudra_host/src/plugins/service/macos/ownership/macos_service_operation_ownership.dart';
import 'package:rudra_persistence_sqlite/rudra_persistence_sqlite.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

import '../../plugins/service/macos/configuration/fixtures/launch_agent_configuration_fixture.dart';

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

    Future<HostInstallation> removal(
      HostRemovalScope scope, {
      String? username,
      required Future<MacOsLoginStatus> Function(
        MacOsLoginOperation,
        DarwinUserIdentity,
      )
      login,
      Future<String?> Function(DarwinUserIdentity)? legacy,
      MacOsServiceOperationOwnership? service,
    }) => compose_macos_host_installation(
      removal_scope: scope,
      username: username,
      directory_services: services,
      validation: validation,
      ownership: ownership,
      administrator_gid: services.user.primary_gid,
      login: login,
      legacy_agent: legacy ?? (_) async => null,
      service_ownership: (user) => user == services.user ? service : null,
      verify_signature: (_) async {},
    );

    Future<File> sidecar(String extension) async {
      final file = File('${validation.database_path}-$extension');
      await file.writeAsString(extension);
      await _chmod('0660', file.path);
      return file;
    }

    test(
      'per-user removal leaves another enrollment and its login intact',
      () async {
        expect((await installation.install()).is_successful, isTrue);
        final other = services.add_fixture_member('fixture-other');
        final registrations = {services.user.uid, other.uid};
        final home = await LaunchAgentConfigurationFixture.create();
        addTearDown(home.dispose);
        final service = MacOsServiceOperationOwnership(
          validation: home.validation,
        );
        final service_lease = await service.acquire();
        await service_lease.release();
        final service_path =
            '${home.library_path}/${MacOsServiceOperationOwnership.lock_name}';

        final operation = await removal(
          HostRemovalScope.user,
          username: services.user.name,
          service: service,
          login: (action, user) async {
            expect(user, services.user);
            if (action == MacOsLoginOperation.unregister)
              registrations.remove(user.uid);
            return registrations.contains(user.uid)
                ? MacOsLoginStatus.enabled
                : MacOsLoginStatus.not_registered;
          },
        );
        expect((await operation.uninstall()).is_successful, isTrue);
        expect(registrations, {other.uid});
        expect(await services.group_members(services.group!), contains(other));
        expect(await File(service_path).exists(), isFalse);
        expect(await Directory(user_runtime).exists(), isFalse);
        expect(await Directory(bundle_directory).exists(), isTrue);
        expect(await File(validation.database_path).exists(), isTrue);
        expect(await ownership.is_provisioned(), isTrue);
        expect((await operation.uninstall()).is_successful, isTrue);
      },
    );

    test('purge retires a service lock created before enrollment', () async {
      final home = await LaunchAgentConfigurationFixture.create();
      addTearDown(home.dispose);
      services.homes[services.user.name] = home.home;
      final service = MacOsServiceOperationOwnership(
        validation: home.validation,
      );
      final lease = await service.acquire();
      final operation = await removal(
        HostRemovalScope.purge,
        service: service,
        login: (_, _) async => fail('The user was never provisioned.'),
      );
      try {
        final blocked = await operation.uninstall(confirm_purge: true);
        expect(
          blocked.entries
              .singleWhere(
                (step) => step.step_id == 'service.user_coordination',
              )
              .status,
          HostInstallStepStatus.blocked,
        );
        expect(await service.inspect_removal(), isNotNull);
      } finally {
        await lease.release();
      }
      expect(
        (await operation.uninstall(confirm_purge: true)).is_successful,
        isTrue,
      );
      expect(await service.inspect_removal(), isNull);
      expect(await ownership.is_provisioned(), isFalse);
    });

    test('machine removal unregisters users missing runtimes and keeps SQLite bytes', () async {
      expect((await installation.install()).is_successful, isTrue);
      final other = services.add_fixture_member('fixture-other');
      final registered = {services.user.uid, other.uid};
      final called = <DarwinUserIdentity>[];
      final database = File(validation.database_path);
      final wal = await sidecar('wal');
      final shm = await sidecar('shm');
      final original = database.readAsBytesSync();
      final sibling = File('${directory.path}/unrelated')
        ..writeAsStringSync('keep');
      final operation = await removal(
        HostRemovalScope.machine,
        login: (action, user) async {
          if (action == MacOsLoginOperation.unregister) {
            expect(Directory(bundle_directory).existsSync(), isTrue);
            expect(await ownership.is_provisioned(), isTrue);
            registered.remove(user.uid);
            called.add(user);
          }
          return registered.contains(user.uid)
              ? MacOsLoginStatus.requires_approval
              : MacOsLoginStatus.not_registered;
        },
      );
      expect(
        (await operation.plan(operation: HostInstallOperation.uninstall))
            .can_execute,
        isTrue,
      );
      expect(registered, hasLength(2));
      final result = await operation.uninstall();
      expect(
        result.entries
            .where((entry) => !entry.is_successful)
            .map((entry) => entry.description),
        isEmpty,
      );
      expect(called, unorderedEquals([services.user, other]));
      expect(result.entries.last.description, contains(ownership.lock_path));
      expect(await Directory(bundle_directory).exists(), isFalse);
      expect(await Directory(validation.runtime_directory).exists(), isFalse);
      expect(await ownership.is_provisioned(), isFalse);
      expect(database.readAsBytesSync(), original);
      expect(wal.readAsStringSync(), 'wal');
      expect(shm.readAsStringSync(), 'shm');
      expect(sibling.readAsStringSync(), 'keep');
      expect(services.authorized, isTrue);
      expect(await File('$bundle_directory.removed').exists(), isTrue);
      expect((await operation.uninstall()).is_successful, isTrue);
      expect(called, hasLength(2));

      final purge = await removal(
        HostRemovalScope.purge,
        login: (_, _) async => fail(
          'The recorded native confirmation is used after bundle removal.',
        ),
      );
      expect(
        (await purge.uninstall(confirm_purge: true)).is_successful,
        isTrue,
      );
      expect(await File('$bundle_directory.removed').exists(), isFalse);
      expect(await Directory(validation.data_directory).exists(), isFalse);
      expect(await ownership.is_provisioned(), isFalse);
      expect(services.group, isNull);
      expect(sibling.readAsStringSync(), 'keep');
    });

    test('complete purge confirms the inventory, retries and supports a fresh install', () async {
      expect((await installation.install()).is_successful, isTrue);
      await sidecar('wal');
      await sidecar('shm');
      final home = await LaunchAgentConfigurationFixture.create();
      addTearDown(home.dispose);
      final service = MacOsServiceOperationOwnership(
        validation: home.validation,
      );
      final service_lease = await service.acquire();
      await service_lease.release();
      final service_path =
          '${home.library_path}/${MacOsServiceOperationOwnership.lock_name}';
      final operation = await removal(
        HostRemovalScope.purge,
        service: service,
        login: (_, _) async => MacOsLoginStatus.not_found,
      );
      expect(() => operation.uninstall(), throwsStateError);
      expect(File(validation.database_path).existsSync(), isTrue);
      final result = await operation.uninstall(confirm_purge: true);
      expect(
        result.entries
            .where((entry) => !entry.is_successful)
            .map((entry) => (entry.description, entry.error)),
        isEmpty,
      );

      final paths = [
        bundle_directory,
        '$bundle_directory.removing',
        '$bundle_directory.removed',
        '$bundle_directory.removed.tmp',
        '$bundle_directory/${MacOsResourceLayout.login_agent_path}',
        '$bundle_directory/${MacOsResourceLayout.library_relative_path}',
        validation.data_directory,
        validation.database_path,
        '${validation.database_path}-wal',
        '${validation.database_path}-shm',
        validation.runtime_directory,
        user_runtime,
        '$user_runtime/${MacOsResourceLayout.lock_name}',
        '$user_runtime/${MacOsResourceLayout.socket_name}',
        service_path,
        ownership.lock_path,
      ];
      for (final path in paths) {
        expect(
          MacOsStorageValidation.inspect_entry(path),
          isNull,
          reason: path,
        );
      }
      expect(await services.resolve_group(MacOsAuthorizedGroup.name), isNull);
      expect(await services.group_ids(services.user.name), isEmpty);
      expect(
        (await operation.uninstall(confirm_purge: true)).is_successful,
        isTrue,
      );
      expect((await installation.install()).is_successful, isTrue);
      expect((await installation.verify()).is_satisfied, isTrue);
    });

    test('unavailable sessions and native unregistration failures preserve the bundle', () async {
      expect((await installation.install()).is_successful, isTrue);
      var session = false;
      var allow_unregister = false;
      final operation = await removal(
        HostRemovalScope.machine,
        login: (action, user) async {
          if (!session)
            throw StateError('Graphical session unavailable for ${user.name}.');
          if (action == MacOsLoginOperation.unregister) {
            if (!allow_unregister)
              throw StateError('Native unregistration refused.');
            return MacOsLoginStatus.not_registered;
          }
          return allow_unregister
              ? MacOsLoginStatus.not_registered
              : MacOsLoginStatus.enabled;
        },
      );

      final unavailable = await operation.uninstall();
      expect(
        unavailable.entries.first.description,
        contains('Graphical session unavailable'),
      );
      expect(Directory(bundle_directory).existsSync(), isTrue);
      session = true;
      final refused = await operation.uninstall();
      expect(refused.entries.first.status, HostInstallStepStatus.failed);
      expect(
        refused.entries.first.error.toString(),
        contains('Native unregistration refused'),
      );
      expect(Directory(bundle_directory).existsSync(), isTrue);
      expect(Directory(user_runtime).existsSync(), isTrue);
      allow_unregister = true;
      expect((await operation.uninstall()).is_successful, isTrue);
    });

    test('missing or damaged bundles and legacy definitions block unconfirmed removal', () async {
      expect((await installation.install()).is_successful, isTrue);
      String? legacy;
      final operation = await removal(
        HostRemovalScope.machine,
        login: (_, _) async => fail('The invalid bundle must not be executed.'),
        legacy: (_) async => legacy,
      );
      final app = Directory(bundle_directory);
      app.renameSync('${app.path}.backup');
      expect(
        (await operation.uninstall()).entries.first.description,
        contains('Restore the trusted Rudra.app'),
      );
      Directory('${app.path}.backup').renameSync(app.path);
      legacy = '/fixture/Library/LaunchAgents/legacy.plist';
      expect(
        (await operation.uninstall()).entries.first.description,
        contains(legacy),
      );
      legacy = null;
      final identity = File(
        '$bundle_directory/${MacOsResourceLayout.login_agent_path}',
      );
      identity.writeAsStringSync('damaged');
      final damaged = await operation.uninstall();
      expect(
        damaged.entries.first.description,
        contains('application definition is incompatible'),
      );
      expect(Directory(user_runtime).existsSync(), isTrue);
      expect(File(validation.database_path).existsSync(), isTrue);
    });

    test(
      'removal preflights unexpected resources and both ownership scopes',
      () async {
        expect((await installation.install()).is_successful, isTrue);
        final unrelated = File('${validation.data_directory}/unrelated')
          ..writeAsStringSync('keep');
        final operation = await removal(
          HostRemovalScope.purge,
          login: (action, _) async {
            expect(action, MacOsLoginOperation.status);
            return MacOsLoginStatus.enabled;
          },
        );
        final blocked = await operation.uninstall(confirm_purge: true);
        expect(
          blocked.entries.any(
            (entry) => entry.description.contains(unrelated.path),
          ),
          isTrue,
        );
        expect(unrelated.readAsStringSync(), 'keep');
        expect(Directory(bundle_directory).existsSync(), isTrue);

        final host = await ownership.acquire_host();
        try {
          await expectLater(
            operation.uninstall(confirm_purge: true),
            throwsA(isA<HostInstallationBusyException>()),
          );
        } finally {
          await host.release();
        }

        final installer = await ownership.acquire_installer();
        try {
          await expectLater(
            operation.uninstall(confirm_purge: true),
            throwsA(isA<HostInstallationBusyException>()),
          );
        } finally {
          await installer.release();
        }
      },
    );

    test('retries a partial purge using the native login receipt', () async {
      expect((await installation.install()).is_successful, isTrue);
      services.fail_delete = true;
      final operation = await removal(
        HostRemovalScope.purge,
        login: (_, _) async => MacOsLoginStatus.not_registered,
      );
      final first = await operation.uninstall(confirm_purge: true);
      expect(first.is_successful, isFalse);
      expect(
        first.entries
            .singleWhere((step) => step.step_id == 'storage.authorized_group')
            .status,
        HostInstallStepStatus.failed,
      );
      expect(Directory(bundle_directory).existsSync(), isFalse);
      expect(Directory(validation.data_directory).existsSync(), isFalse);
      expect(File('$bundle_directory.removed').existsSync(), isTrue);
      expect(await ownership.is_provisioned(), isTrue);

      services.fail_delete = false;
      expect(
        (await operation.uninstall(confirm_purge: true)).is_successful,
        isTrue,
      );
      expect(services.group, isNull);
      expect(await ownership.is_provisioned(), isFalse);
    });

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

  bool fail_delete = false;
  final other_members = <DarwinUserIdentity>[];

  DarwinUserIdentity add_fixture_member(String name) {
    final other = (
      name: name,
      uid: user.uid + 1000,
      primary_gid: user.primary_gid,
    );
    other_members.add(other);
    return other;
  }

  /// Records native group mutation intentions.
  final mutations = <String>[];

  /// Resolves the isolated intended [username].
  @override
  Future<DarwinUserIdentity> resolve_user(String username) async {
    for (final other in other_members) {
      if (other.name == username) return other;
    }
    if (username != user.name) {
      throw const DarwinDirectoryServicesException('Unknown fixture user.');
    }

    return user;
  }

  @override
  Future<Map<String, String>> local_home_paths() async => homes;

  final homes = <String, String>{};

  @override
  Future<DarwinUserIdentity> resolve_uid(int uid) async {
    if (uid != user.uid) throw StateError('Unknown fixture UID.');
    return user;
  }

  @override
  Future<List<DarwinUserIdentity>> group_members(
    DarwinGroupIdentity group,
  ) async => [
    if (authorized) ...[user, ...other_members],
  ];

  @override
  Future<void> delete_group(DarwinGroupIdentity group) async {
    expect(group, this.group);
    if (fail_delete) throw StateError('Fixture group deletion failed.');
    this.group = null;
    authorized = false;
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
