import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:test/test.dart';

/// Verifies native Directory Services command execution and interpretation.
///
/// Every native process is substituted with an isolated fixture.
/// No test creates or modifies actual operating-system identities.
void main() {
  late _DirectoryServicesFixture fixture;
  late DarwinDirectoryServices services;

  setUp(() {
    fixture = _DirectoryServicesFixture();

    services = DarwinDirectoryServices(
      run: fixture.run,
      effective_uid: () => 0,
    );
  });

  group('DarwinDirectoryServices', () {
    test('resolves the explicitly supplied account', () async {
      final user = await services.resolve_user('alice');

      expect(user.name, 'alice');
      expect(user.uid, 501);
      expect(user.primary_gid, 20);
    });

    test('rejects unsupported account names', () async {
      for (final name in ['501', '-u', '../alice', '']) {
        await expectLater(
          services.resolve_user(name),
          throwsA(isA<DarwinDirectoryServicesException>()),
        );
      }

      expect(fixture.commands, isEmpty);
    });

    test('rejects a noncanonical account name', () async {
      fixture.canonical_username = 'different-user';

      await expectLater(
        services.resolve_user('alice'),
        throwsA(isA<DarwinDirectoryServicesException>()),
      );
    });

    test('resolves group membership for the intended user', () async {
      final groups = await services.group_ids('alice');

      expect(groups, {20, 80});

      expect(fixture.commands.single, '/usr/bin/id -G alice');
    });

    test('reports an absent local and system group', () async {
      expect(await services.resolve_group('rudra'), isNull);
    });

    test('creates a local group without selecting a GID', () async {
      await services.create_group(
        name: 'rudra',
        real_name: 'Rudra Authorized Users',
      );

      expect(
        fixture.commands.last,
        '/usr/sbin/dseditgroup -o create '
        '-n /Local/Default '
        '-r Rudra Authorized Users rudra',
      );

      final group = await services.resolve_group('rudra');

      expect(group?.gid, 700);
      expect(group?.real_name, 'Rudra Authorized Users');
    });

    test('resolves an existing local group', () async {
      fixture.group_exists = true;

      final group = await services.resolve_group('rudra');

      expect(group?.name, 'rudra');
      expect(group?.gid, 700);
      expect(group?.real_name, 'Rudra Authorized Users');
    });

    test('rejects replacement of an existing group', () async {
      fixture.group_exists = true;

      await expectLater(
        services.create_group(name: 'rudra', real_name: 'Replacement'),
        throwsA(isA<DarwinDirectoryServicesException>()),
      );

      expect(fixture.mutation_count, 0);
    });

    test('rejects a group outside the local directory', () async {
      fixture.external_group_exists = true;

      await expectLater(
        services.resolve_group('rudra'),
        throwsA(isA<DarwinDirectoryServicesException>()),
      );
    });

    test('rejects a conflicting local group identifier', () async {
      fixture.group_exists = true;
      fixture.duplicate_gid = true;

      await expectLater(
        services.resolve_group('rudra'),
        throwsA(isA<DarwinDirectoryServicesException>()),
      );
    });

    test('rejects inconsistent numeric group resolution', () async {
      fixture.group_exists = true;
      fixture.conflicting_numeric_lookup = true;

      await expectLater(
        services.resolve_group('rudra'),
        throwsA(isA<DarwinDirectoryServicesException>()),
      );
    });

    test('rejects malformed native group enumeration', () async {
      fixture.malformed_groups = true;

      await expectLater(
        services.resolve_group('rudra'),
        throwsA(isA<DarwinDirectoryServicesException>()),
      );
    });

    test('does not interpret native failures as absence', () async {
      fixture.fail_commands = true;

      await expectLater(
        services.resolve_group('rudra'),
        throwsA(isA<DarwinDirectoryServicesException>()),
      );
    });

    test('adds the intended user to the resolved group', () async {
      fixture.group_exists = true;

      final user = await services.resolve_user('alice');
      final group = (await services.resolve_group('rudra'))!;

      await services.add_member(group: group, user: user);

      expect(
        fixture.commands.last,
        '/usr/sbin/dseditgroup -o edit '
        '-n /Local/Default -a alice -t user rudra',
      );

      expect(await services.group_ids('alice'), {20, 80, 700});
    });

    test('repeated membership addition does not mutate', () async {
      fixture.group_exists = true;
      fixture.member_exists = true;

      final user = await services.resolve_user('alice');
      final group = (await services.resolve_group('rudra'))!;

      await services.add_member(group: group, user: user);

      expect(fixture.mutation_count, 0);
    });

    test(
      'discovers and checks group members before retiring the exact record',
      () async {
        fixture.group_exists = true;
        fixture.member_exists = true;
        final group = (await services.resolve_group('rudra'))!;
        expect(await services.group_members(group), [
          await services.resolve_uid(501),
        ]);
        await services.delete_group(group);
        expect(
          fixture.commands.last,
          '/usr/bin/dscl /Local/Default -delete /Groups/rudra',
        );
        expect(await services.resolve_group('rudra'), isNull);
        expect(await services.group_ids('alice'), {20, 80});
      },
    );

    test('ambiguous group authorization blocks deletion', () async {
      fixture.group_exists = true;
      fixture.member_exists = true;
      final group = (await services.resolve_group('rudra'))!;
      fixture.primary_group_in_use = true;
      await expectLater(
        services.delete_group(group),
        throwsA(isA<DarwinDirectoryServicesException>()),
      );
      fixture.primary_group_in_use = false;
      fixture.wrong_member_uuid = true;
      await expectLater(
        services.delete_group(group),
        throwsA(isA<DarwinDirectoryServicesException>()),
      );
      expect(fixture.mutation_count, 0);
    });

    test(
      'local account enumeration preserves spaces in configured homes',
      () async {
        expect(await services.local_home_paths(), {
          'alice': '/Users/Alice Example',
          '_daemon': '/var/empty',
        });
      },
    );

    test('rejects a changed user identity before mutation', () async {
      fixture.group_exists = true;

      final user = await services.resolve_user('alice');
      final group = (await services.resolve_group('rudra'))!;

      fixture.user_uid = 502;

      await expectLater(
        services.add_member(group: group, user: user),
        throwsA(isA<DarwinDirectoryServicesException>()),
      );

      expect(fixture.mutation_count, 0);
    });

    test('rejects mutations without administrator identity', () async {
      final unauthorized = DarwinDirectoryServices(
        run: fixture.run,
        effective_uid: () => 501,
      );

      await expectLater(
        unauthorized.create_group(
          name: 'rudra',
          real_name: 'Rudra Authorized Users',
        ),
        throwsA(isA<DarwinDirectoryServicesException>()),
      );

      expect(fixture.commands, isEmpty);
    });
  });
}

/// Simulates Directory Services commands and native identity state.
final class _DirectoryServicesFixture {
  /// Records every attempted native command.
  final commands = <String>[];

  /// Whether the dedicated local group exists.
  bool group_exists = false;

  /// Whether the intended user is already a group member.
  bool member_exists = false;

  /// Whether the group name resolves outside the local node.
  bool external_group_exists = false;

  /// Whether another local group shares the dedicated GID.
  bool duplicate_gid = false;

  /// Whether numeric lookup resolves an incompatible group.
  bool conflicting_numeric_lookup = false;

  /// Whether group enumeration returns malformed data.
  bool malformed_groups = false;

  /// Whether native commands fail.
  bool fail_commands = false;
  bool primary_group_in_use = false;
  bool wrong_member_uuid = false;

  /// Canonical username returned by native account lookup.
  String canonical_username = 'alice';

  /// Native UID returned for the intended account.
  int user_uid = 501;

  /// Number of attempted native mutation commands.
  int mutation_count = 0;

  /// Executes a synthetic native command.
  ///
  /// [executable] and [arguments] must match supported fixture
  /// operations. Unexpected commands fail the test.
  Future<ProcessResult> run(String executable, List<String> arguments) async {
    final command = '$executable ${arguments.join(' ')}';

    commands.add(command);

    if (fail_commands) {
      return ProcessResult(0, 1, '', 'Native operation failed.');
    }

    switch (command) {
      case '/usr/bin/id -un alice':
        return _success(canonical_username);

      case '/usr/bin/id -u alice':
        return _success(user_uid.toString());

      case '/usr/bin/id -g alice':
        return _success('20');

      case '/usr/bin/id -G alice':
        return _success(member_exists ? '20 80 700' : '20 80');

      case '/usr/bin/dscl /Local/Default -list /Groups PrimaryGroupID':
        if (malformed_groups) {
          return _success('Unexpected native record');
        }

        return _success(
          [
            'staff 20',
            'admin 80',
            if (group_exists) 'rudra 700',
            if (duplicate_gid) 'other 700',
          ].join('\n'),
        );

      case '/usr/bin/dscacheutil -q group -a name rudra':
        return _success(
          group_exists || external_group_exists
              ? 'name: rudra\npassword: *\ngid: 700'
              : '',
        );

      case '/usr/bin/dscacheutil -q group -a gid 700':
        return _success(
          conflicting_numeric_lookup
              ? 'name: other\ngid: 700'
              : 'name: rudra\ngid: 700',
        );

      case '/usr/bin/dscl /Local/Default -list /Users NFSHomeDirectory':
        return _success(
          'alice             /Users/Alice Example\n_daemon           /var/empty',
        );

      case '/usr/bin/dscacheutil -q user -a uid 501':
        return _success('name: alice\nuid: 501\ngid: 20');

      case '/usr/bin/dscl /Local/Default -search /Users PrimaryGroupID 700':
        return _success(
          primary_group_in_use ? 'alice    PrimaryGroupID = (700)' : '',
        );

      case '/usr/bin/dscl /Local/Default -read /Groups/rudra':
        return _success(
          member_exists
              ? 'GroupMembers: $member_uuid\nGroupMembership: alice'
              : '',
        );

      case '/usr/bin/dscl /Search -read /Users/alice GeneratedUID':
        return _success(
          wrong_member_uuid
              ? 'GeneratedUID: Other'
              : 'GeneratedUID: $member_uuid',
        );

      case '/usr/bin/dscl /Local/Default -delete /Groups/rudra':
        mutation_count++;
        group_exists = false;
        member_exists = false;
        return _success('');

      case '/usr/bin/dscl /Local/Default -read /Groups/rudra RealName':
        return _success('RealName:\n Rudra Authorized Users');

      case '/usr/sbin/dseditgroup -o create '
          '-n /Local/Default '
          '-r Rudra Authorized Users rudra':
        mutation_count++;
        group_exists = true;

        return _success('');

      case '/usr/sbin/dseditgroup -o edit '
          '-n /Local/Default -a alice -t user rudra':
        mutation_count++;
        member_exists = true;

        return _success('');

      default:
        throw StateError('Unexpected fixture command: $command');
    }
  }

  static const member_uuid = '2D561758-7A25-4B29-B1D5-90FFE03D22AC';

  /// Creates a successful native process result with [output].
  ProcessResult _success(String output) {
    return ProcessResult(0, 0, output, '');
  }
}
