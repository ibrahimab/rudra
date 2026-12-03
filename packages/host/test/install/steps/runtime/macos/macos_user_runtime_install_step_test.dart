import 'dart:io';

import 'package:rudra_host/rudra_host.dart';
import 'package:rudra_host/src/install/macos/macos_installation_context.dart';
import 'package:rudra_host/src/install/steps/runtime/macos/macos_user_runtime_install_step.dart';
import 'package:rudra_host/src/install/steps/storage/macos/macos_group_membership_install_step.dart';
import 'package:rudra_host/src/install/steps/storage/macos/macos_shared_storage_install_steps.dart';
import 'package:rudra_host/src/storage/macos/macos_authorized_group.dart';
import 'package:rudra_host/src/storage/macos/macos_storage_validation.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

/// Verifies private runtime installation using isolated native resources.
///
/// Tests substitute Directory Services identities and use the actual
/// Darwin filesystem and host ownership implementations.
///
/// No test accesses production resources or requires root privileges.
void main() {
  late Directory directory;
  late MacOsStorageValidation validation;
  late _DirectoryServices services;
  late MacOsUserRuntimeInstallStep step;
  late HostInstaller installer;

  group('MacOsUserRuntimeInstallStep', () {
    setUp(() async {
      final fixture = await Directory.systemTemp.createTemp('rur-');

      directory = Directory(await fixture.resolveSymbolicLinks());

      final native = DarwinLStat().inspect(directory.path);

      services = _DirectoryServices(
        user: (name: 'fixture-user', uid: native.uid, primary_gid: native.gid),
        group_id: native.gid,
      );

      validation = MacOsStorageValidation(
        data_directory: '${directory.path}/Rudra',
        administrator_uid: native.uid,
      );

      await Directory(validation.data_directory).create();

      await Directory(validation.runtime_directory).create();

      await _chmod('1770', validation.data_directory);

      await _chmod('0750', validation.runtime_directory);

      step = MacOsUserRuntimeInstallStep(
        context: MacOsInstallationContext(user: services.user),
        directory_services: services,
        validation: validation,
      );

      installer = HostInstaller(
        steps: [
          step,
          const _EstablishedPrerequisite(MacOsRuntimeParentInstallStep.step_id),
          const _EstablishedPrerequisite(
            MacOsGroupMembershipInstallStep.step_id,
          ),
        ],
      );
    });

    tearDown(() async {
      await directory.delete(recursive: true);
    });

    test('construction and planning are read-only', () async {
      final plan = await installer.plan();

      expect(plan.can_execute, isTrue);
      expect(plan.is_satisfied, isFalse);

      expect(Directory(step.runtime_directory).existsSync(), isFalse);
    });

    test('declares its runtime and authorization prerequisites', () {
      expect(step.prerequisites, {
        MacOsRuntimeParentInstallStep.step_id,
        MacOsGroupMembershipInstallStep.step_id,
      });
    });

    test('missing runtime parent permits initial planning', () async {
      await Directory(validation.runtime_directory).delete();

      final inspection = await step.inspect(HostInstallOperation.install);

      expect(inspection.disposition, HostInstallDisposition.change_required);

      expect(Directory(step.runtime_directory).existsSync(), isFalse);
    });

    test('missing runtime parent prevents mutation', () async {
      await Directory(validation.runtime_directory).delete();

      await expectLater(step.install(), throwsA(isA<FileSystemException>()));

      expect(Directory(step.runtime_directory).existsSync(), isFalse);
    });

    test('missing membership prevents mutation', () async {
      services.authorized = false;

      await expectLater(step.install(), throwsA(isA<FileSystemException>()));

      expect(Directory(step.runtime_directory).existsSync(), isFalse);
    });

    test('changed intended identity blocks installation', () async {
      services.user = (
        name: services.user.name,
        uid: services.user.uid + 1,
        primary_gid: services.user.primary_gid,
      );

      final result = await installer.install();

      expect(result.is_successful, isFalse);

      expect(Directory(step.runtime_directory).existsSync(), isFalse);
    });

    test('establishes a private user-owned runtime directory', () async {
      final result = await installer.install();

      expect(result.is_successful, isTrue);

      final native = DarwinLStat().inspect(step.runtime_directory);

      expect(native.uid, services.user.uid);
      expect(native.gid, services.user.primary_gid);
      expect(native.permissions, 0x01C0);

      expect(Directory(step.runtime_directory).listSync(), isEmpty);

      expect((await installer.verify()).is_satisfied, isTrue);
    });

    test('repeated installation preserves directory identity', () async {
      await step.install();

      final original = DarwinLStat().inspect(step.runtime_directory);

      final result = await installer.install();

      expect(result.is_successful, isTrue);

      expect(
        result.entries.map((entry) => entry.status),
        everyElement(HostInstallStepStatus.unchanged),
      );

      final current = DarwinLStat().inspect(step.runtime_directory);

      expect(current.inode, original.inode);
      expect(current.device_id, original.device_id);
    });

    test('rejects unsafe permissions without repairing them', () async {
      await Directory(step.runtime_directory).create();

      await _chmod('0755', step.runtime_directory);

      final result = await installer.install();

      expect(result.is_successful, isFalse);

      expect(DarwinLStat().inspect(step.runtime_directory).permissions, 0x01ED);
    });

    test('rejects symbolic runtime directories', () async {
      final target = Directory('${directory.path}/unrelated');

      await target.create();

      final evidence = File('${target.path}/evidence');

      await evidence.writeAsString('unchanged');

      await Link(step.runtime_directory).create(target.path);

      final result = await installer.install();

      expect(result.is_successful, isFalse);
      expect(await evidence.readAsString(), 'unchanged');
    });

    test('rejects extended runtime directory ACLs', () async {
      await step.install();

      final result = await Process.run('/bin/chmod', [
        '+a',
        'everyone allow read',
        step.runtime_directory,
      ]);

      expect(result.exitCode, 0);

      final plan = await installer.plan();

      expect(plan.can_execute, isFalse);

      expect(
        DarwinLStat().inspect_security(step.runtime_directory).has_extended_acl,
        isTrue,
      );
    });

    test('the native host accepts the provisioned directory', () async {
      await step.install();

      final ownership = MacOsHostOwnershipProvider(
        runtime_directory: step.runtime_directory,
      );

      final lease = await ownership.acquire();

      try {
        expect(
          File(
            '${step.runtime_directory}/'
            '${MacOsResourceLayout.lock_name}',
          ).existsSync(),
          isTrue,
        );
      } finally {
        await lease.release();
      }
    });

    test('uninstallation removes an empty runtime directory', () async {
      await step.install();

      final result = await installer.uninstall();

      expect(result.is_successful, isTrue);

      expect(Directory(step.runtime_directory).existsSync(), isFalse);

      expect(Directory(validation.runtime_directory).existsSync(), isTrue);
    });

    test('uninstallation removes an inactive ownership lock', () async {
      await step.install();

      final ownership = MacOsHostOwnershipProvider(
        runtime_directory: step.runtime_directory,
      );

      final lease = await ownership.acquire();

      await lease.release();

      final result = await installer.uninstall();

      expect(result.is_successful, isTrue);

      expect(Directory(step.runtime_directory).existsSync(), isFalse);
    });

    test('uninstallation removes an abandoned host endpoint alongside its inactive lock', () async {
      await step.install();
      final ownership = MacOsHostOwnershipProvider(
        runtime_directory: step.runtime_directory,
      );
      final lease = await ownership.acquire();
      final path =
          '${step.runtime_directory}/${MacOsResourceLayout.socket_name}';
      final staging = '${step.runtime_directory}/socket';
      final server = await ServerSocket.bind(
        InternetAddress(staging, type: InternetAddressType.unix),
        0,
      );
      try {
        await _chmod('0600', staging);
        // Keep the socket inode at the managed path after the listener
        // closes and Dart cleans up its original bind pathname.
        await File(staging).rename(path);
      } finally {
        await server.close();
        await lease.release();
      }

      expect(
        FileSystemEntity.typeSync(path),
        FileSystemEntityType.unixDomainSock,
      );
      expect((await installer.uninstall()).is_successful, isTrue);
      expect(Directory(step.runtime_directory).existsSync(), isFalse);
    });

    test('uninstallation rejects active host ownership', () async {
      await step.install();

      final ownership = MacOsHostOwnershipProvider(
        runtime_directory: step.runtime_directory,
      );

      final lease = await ownership.acquire();

      try {
        final result = await installer.uninstall();

        expect(result.is_successful, isFalse);

        expect(Directory(step.runtime_directory).existsSync(), isTrue);

        expect(
          File(
            '${step.runtime_directory}/'
            '${MacOsResourceLayout.lock_name}',
          ).existsSync(),
          isTrue,
        );
      } finally {
        await lease.release();
      }
    });

    test('uninstallation preserves unexpected directory contents', () async {
      await step.install();

      final evidence = File('${step.runtime_directory}/unrelated');

      await evidence.writeAsString('retain this');

      final result = await installer.uninstall();

      expect(result.is_successful, isFalse);
      expect(await evidence.readAsString(), 'retain this');
    });

    test('uninstallation preserves unexpected socket entries', () async {
      await step.install();

      final socket = File(
        '${step.runtime_directory}/'
        '${MacOsResourceLayout.socket_name}',
      );

      await socket.writeAsString('unexpected endpoint');

      final result = await installer.uninstall();

      expect(result.is_successful, isFalse);
      expect(await socket.readAsString(), 'unexpected endpoint');
    });

    test('uninstallation rejects a symbolic ownership lock', () async {
      await step.install();

      final evidence = File('${directory.path}/evidence');

      await evidence.writeAsString('retain this');

      await Link(
        '${step.runtime_directory}/'
        '${MacOsResourceLayout.lock_name}',
      ).create(evidence.path);

      final result = await installer.uninstall();

      expect(result.is_successful, isFalse);
      expect(await evidence.readAsString(), 'retain this');
    });

    test('uninstallation preserves sibling runtime directories', () async {
      await step.install();

      final sibling = Directory(
        '${validation.runtime_directory}/${services.user.uid + 1}',
      );

      await sibling.create();

      final evidence = File('${sibling.path}/evidence');

      await evidence.writeAsString('another user');

      final result = await installer.uninstall();

      expect(result.is_successful, isTrue);

      expect(Directory(step.runtime_directory).existsSync(), isFalse);

      expect(await evidence.readAsString(), 'another user');
    });

    test('repeated uninstallation requires no mutation', () async {
      await step.install();

      expect((await installer.uninstall()).is_successful, isTrue);

      final result = await installer.uninstall();

      expect(result.is_successful, isTrue);

      expect(
        result.entries.map((entry) => entry.status),
        everyElement(HostInstallStepStatus.unchanged),
      );
    });
  }, skip: !Platform.isMacOS);
}

/// Assigns native [mode] to the isolated resource at [path].
///
/// Fails the test if the native permission operation fails.
Future<void> _chmod(String mode, String path) async {
  final result = await Process.run('/bin/chmod', [mode, path]);

  expect(result.exitCode, 0, reason: result.stderr.toString());
}

/// Supplies isolated Directory Services identities and authorization.
///
/// Native account and group mutations are prohibited.
final class _DirectoryServices implements DarwinDirectoryServices {
  @override
  Future<Map<String, String>> local_home_paths() async => {};

  @override
  Future<DarwinUserIdentity> resolve_uid(int uid) =>
      throw UnsupportedError('UID lookup is outside this fixture.');
  @override
  Future<List<DarwinUserIdentity>> group_members(DarwinGroupIdentity group) =>
      throw UnsupportedError('Group enumeration is outside this fixture.');
  @override
  Future<void> delete_group(DarwinGroupIdentity group) =>
      throw UnsupportedError('Group removal is outside this fixture.');

  /// Creates a fixture for [user] and the authorized [group_id].
  _DirectoryServices({required this.user, required this.group_id});

  /// Current intended native identity.
  DarwinUserIdentity user;

  /// Native group identifier used by the fixture.
  final int group_id;

  /// Whether the intended user has group authorization.
  bool authorized = true;

  /// Returns the isolated intended account.
  @override
  Future<DarwinUserIdentity> resolve_user(String username) async {
    if (username != user.name) {
      throw const DarwinDirectoryServicesException('Unknown fixture user.');
    }

    return user;
  }

  /// Returns the recognized fixture authorization group.
  @override
  Future<DarwinGroupIdentity?> resolve_group(String name) async {
    if (name != MacOsAuthorizedGroup.name) {
      return null;
    }

    return (
      name: name,
      gid: group_id,
      real_name: MacOsAuthorizedGroup.real_name,
    );
  }

  /// Returns the fixture user's simulated group authorization.
  @override
  Future<Set<int>> group_ids(String username) async {
    return authorized ? {group_id} : {};
  }

  /// Rejects group creation outside the owning feature tests.
  @override
  Future<void> create_group({
    required String name,
    required String real_name,
  }) async {
    throw UnsupportedError('Runtime tests must not create groups.');
  }

  /// Rejects membership mutation outside the owning feature tests.
  @override
  Future<void> add_member({
    required DarwinGroupIdentity group,
    required DarwinUserIdentity user,
  }) async {
    throw UnsupportedError('Runtime tests must not modify group membership.');
  }
}

/// Represents an already established installation prerequisite.
///
/// Shared storage and authorization have their own isolated tests.
final class _EstablishedPrerequisite implements HostInstallStep {
  /// Creates an inactive prerequisite identified by [id].
  const _EstablishedPrerequisite(this.id);

  /// Stable identifier of the established prerequisite.
  @override
  final String id;

  /// The isolated prerequisite has no further dependencies.
  @override
  Set<String> get prerequisites => const {};

  /// Reports the prerequisite as already satisfied.
  @override
  Future<HostInstallInspection> inspect(HostInstallOperation operation) async {
    return const HostInstallInspection(
      disposition: HostInstallDisposition.satisfied,
      description: 'Isolated prerequisite is established.',
    );
  }

  /// Performs no additional installation mutation.
  @override
  Future<void> install() async {}

  /// Retains the established prerequisite.
  @override
  Future<void> uninstall() async {}
}
