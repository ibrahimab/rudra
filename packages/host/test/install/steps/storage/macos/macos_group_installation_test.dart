import 'package:rudra_host/src/install/macos/macos_installation_context.dart';
import 'package:rudra_host/src/install/steps/storage/macos/macos_authorized_group_install_step.dart';
import 'package:rudra_host/src/install/steps/storage/macos/macos_group_membership_install_step.dart';
import 'package:rudra_host/src/storage/macos/macos_authorized_group.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

/// Verifies native group installation contributions through [HostInstaller].
///
/// Synthetic Directory Services operations isolate installation policy
/// from native command execution and operating-system resources.
void main() {
  late _TestDirectoryServices services;
  late MacOsInstallationContext context;
  late HostInstaller installer;

  setUp(() {
    services = _TestDirectoryServices();

    context = MacOsInstallationContext(user: services.user);

    // Supply the dependent step first to verify that the portable
    // installer establishes the correct dependency ordering.
    installer = HostInstaller(
      steps: [
        MacOsGroupMembershipInstallStep(
          context: context,
          directory_services: services,
        ),
        MacOsAuthorizedGroupInstallStep(directory_services: services),
      ],
    );
  });

  group('macOS group installation', () {
    test('context rejects root as the intended host user', () {
      expect(
        () => MacOsInstallationContext(
          user: (name: 'root', uid: 0, primary_gid: 0),
        ),
        throwsArgumentError,
      );
    });

    test('context resolves the explicitly supplied user', () async {
      final resolved = await MacOsInstallationContext.resolve(
        username: 'alice',
        directory_services: services,
      );

      expect(resolved.user, services.user);
      expect(services.mutations, isEmpty);
    });

    test('construction performs no mutations', () {
      expect(services.mutations, isEmpty);
      expect(services.group, isNull);
    });

    test('fresh installation plan is read-only and executable', () async {
      final plan = await installer.plan();

      expect(plan.can_execute, isTrue);
      expect(plan.is_satisfied, isFalse);

      expect(plan.entries.map((entry) => entry.step_id), [
        MacOsAuthorizedGroupInstallStep.step_id,
        MacOsGroupMembershipInstallStep.step_id,
      ]);

      expect(plan.entries.map((entry) => entry.inspection.disposition), [
        HostInstallDisposition.change_required,
        HostInstallDisposition.change_required,
      ]);

      expect(services.mutations, isEmpty);
      expect(services.group, isNull);
    });

    test('creates the group before granting membership', () async {
      final result = await installer.install();

      expect(result.is_successful, isTrue);

      expect(result.entries.map((entry) => entry.status), [
        HostInstallStepStatus.applied,
        HostInstallStepStatus.applied,
      ]);

      expect(services.mutations, ['create_group', 'add_member']);

      expect(services.groups, contains(services.group!.gid));

      expect((await installer.verify()).is_satisfied, isTrue);
    });

    test('repeated installation performs no additional mutations', () async {
      expect((await installer.install()).is_successful, isTrue);

      services.mutations.clear();

      final result = await installer.install();

      expect(result.is_successful, isTrue);

      expect(
        result.entries.map((entry) => entry.status),
        everyElement(HostInstallStepStatus.unchanged),
      );

      expect(services.mutations, isEmpty);
    });

    test('existing recognized group is reused', () async {
      services.group = _TestDirectoryServices.authorized_group;

      final result = await installer.install();

      expect(result.is_successful, isTrue);

      expect(result.entries.map((entry) => entry.status), [
        HostInstallStepStatus.unchanged,
        HostInstallStepStatus.applied,
      ]);

      expect(services.mutations, ['add_member']);
    });

    test('unrecognized existing group blocks all mutations', () async {
      services.group = (
        name: MacOsAuthorizedGroup.name,
        gid: 700,
        real_name: 'Unrelated Group',
      );

      final plan = await installer.plan();

      expect(plan.can_execute, isFalse);

      final result = await installer.install();

      expect(result.is_successful, isFalse);
      expect(services.mutations, isEmpty);
      expect(services.group?.real_name, 'Unrelated Group');
    });

    test('changed intended user blocks installation', () async {
      services.user = (name: 'alice', uid: 502, primary_gid: 20);

      final result = await installer.install();

      expect(result.is_successful, isFalse);
      expect(services.mutations, isEmpty);
      expect(services.group, isNull);
    });

    test('missing prerequisite prevents direct membership mutation', () async {
      final step = MacOsGroupMembershipInstallStep(
        context: context,
        directory_services: services,
      );

      await expectLater(
        step.install(),
        throwsA(isA<DarwinDirectoryServicesException>()),
      );

      expect(services.mutations, isEmpty);
    });

    test('group creation failure prevents membership execution', () async {
      services.fail_creation = true;

      final result = await installer.install();

      expect(result.is_successful, isFalse);

      expect(result.entries.map((entry) => entry.status), [
        HostInstallStepStatus.failed,
        HostInstallStepStatus.not_attempted,
      ]);

      expect(services.mutations, ['create_group']);
      expect(services.group, isNull);
    });

    test('membership failure retains the created group', () async {
      services.fail_membership = true;

      final result = await installer.install();

      expect(result.is_successful, isFalse);

      expect(result.entries.map((entry) => entry.status), [
        HostInstallStepStatus.applied,
        HostInstallStepStatus.failed,
      ]);

      expect(services.group, isNotNull);
      expect(services.groups, isNot(contains(700)));
    });

    test('successful native return requires verified membership', () async {
      services.ignore_membership = true;

      final result = await installer.install();

      expect(result.is_successful, isFalse);

      expect(result.entries.last.status, HostInstallStepStatus.failed);

      expect(services.group, isNotNull);
      expect(services.groups, isNot(contains(700)));
    });

    test('retry completes a partially installed authorization', () async {
      services.fail_membership = true;

      expect((await installer.install()).is_successful, isFalse);

      services.fail_membership = false;
      services.mutations.clear();

      final result = await installer.install();

      expect(result.is_successful, isTrue);
      expect(services.mutations, ['add_member']);
    });

    test('uninstallation retains group and membership', () async {
      expect((await installer.install()).is_successful, isTrue);

      services.mutations.clear();

      final result = await installer.uninstall();

      expect(result.is_successful, isTrue);

      expect(result.entries.map((entry) => entry.step_id), [
        MacOsGroupMembershipInstallStep.step_id,
        MacOsAuthorizedGroupInstallStep.step_id,
      ]);

      expect(
        result.entries.map((entry) => entry.status),
        everyElement(HostInstallStepStatus.unchanged),
      );

      expect(services.group, isNotNull);
      expect(services.groups, contains(700));
      expect(services.mutations, isEmpty);
    });
  });
}

/// Isolated Directory Services implementation for installation policy tests.
final class _TestDirectoryServices implements DarwinDirectoryServices {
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

  /// Recognized dedicated group returned by successful creation.
  static const DarwinGroupIdentity authorized_group = (
    name: MacOsAuthorizedGroup.name,
    gid: 700,
    real_name: MacOsAuthorizedGroup.real_name,
  );

  /// Current native account identity.
  DarwinUserIdentity user = (name: 'alice', uid: 501, primary_gid: 20);

  /// Current native group, when established.
  DarwinGroupIdentity? group;

  /// Current native group memberships of the intended user.
  final groups = <int>{20, 80};

  /// Records attempted native mutation operations.
  final mutations = <String>[];

  /// Whether group creation should fail.
  bool fail_creation = false;

  /// Whether membership modification should fail.
  bool fail_membership = false;

  /// Whether membership returns successfully without changing state.
  bool ignore_membership = false;

  @override
  Future<DarwinUserIdentity> resolve_user(String username) async {
    if (username != user.name) {
      throw const DarwinDirectoryServicesException('User does not exist.');
    }

    return user;
  }

  @override
  Future<DarwinGroupIdentity?> resolve_group(String name) async {
    return group;
  }

  @override
  Future<Set<int>> group_ids(String username) async {
    return Set<int>.unmodifiable(groups);
  }

  @override
  Future<void> create_group({
    required String name,
    required String real_name,
  }) async {
    mutations.add('create_group');

    if (fail_creation) {
      throw const DarwinDirectoryServicesException('Group creation failed.');
    }

    group = (name: name, gid: authorized_group.gid, real_name: real_name);
  }

  @override
  Future<void> add_member({
    required DarwinGroupIdentity group,
    required DarwinUserIdentity user,
  }) async {
    mutations.add('add_member');

    if (fail_membership) {
      throw const DarwinDirectoryServicesException(
        'Membership modification failed.',
      );
    }

    if (!ignore_membership) {
      groups.add(group.gid);
    }
  }
}
