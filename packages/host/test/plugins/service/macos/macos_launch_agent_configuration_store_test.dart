import 'dart:io';

import 'package:rudra_host/src/plugins/service/macos/macos_launch_agent_configuration.dart';
import 'package:rudra_host/src/plugins/service/macos/macos_launch_agent_configuration_store.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:test/test.dart';

/// Verifies managed LaunchAgent configuration using disposable
/// native filesystem resources.
///
/// No test accesses the user's actual LaunchAgents directory
/// or invokes launchctl.
void main() {
  group('MacOsLaunchAgentConfigurationStore', () {
    late _ConfigurationFixture fixture;

    setUp(() async {
      fixture = await _ConfigurationFixture.create();
    });

    tearDown(() async {
      await fixture.dispose();
    });

    test('construction performs no filesystem mutation', () {
      expect(Directory(fixture.agents_path).existsSync(), isFalse);

      expect(fixture.resolution_count, 0);
    });

    test('inspection does not create missing directories', () async {
      final observation = await fixture.store.inspect();

      expect(observation.path, fixture.configuration_path);
      expect(observation.configuration, isNull);

      expect(Directory(fixture.agents_path).existsSync(), isFalse);
    });

    test('installs the default managed configuration', () async {
      await fixture.store.install();

      final observation = await fixture.store.inspect();

      expect(observation.configuration, isNotNull);
      expect(observation.configuration?.start_on_login, isFalse);

      final metadata = DarwinLStat().inspect(fixture.configuration_path);

      expect(metadata.uid, fixture.user.uid);
      expect(metadata.permissions, 0x180);
      expect(metadata.links, 1);
      expect(metadata.type, DarwinFileType.regular_file);

      expect(
        File(fixture.configuration_path).readAsStringSync(),
        const MacOsLaunchAgentConfiguration().render(),
      );
    });

    test('creates a private LaunchAgents directory', () async {
      await fixture.store.install();

      final metadata = DarwinLStat().inspect(fixture.agents_path);

      expect(metadata.uid, fixture.user.uid);
      expect(metadata.permissions, 0x1C0);
    });

    test('preserves existing compatible directories', () async {
      await fixture.create_agents();

      await fixture.chmod(fixture.agents_path, '0755');

      final before = DarwinLStat().inspect(fixture.agents_path);

      await fixture.store.install();

      final after = DarwinLStat().inspect(fixture.agents_path);

      expect(after.inode, before.inode);
      expect(after.permissions, before.permissions);
    });

    test('repeated installation preserves file identity', () async {
      await fixture.store.install();

      final before = DarwinLStat().inspect(fixture.configuration_path);

      await fixture.store.install();

      final after = DarwinLStat().inspect(fixture.configuration_path);

      expect(after.device_id, before.device_id);
      expect(after.inode, before.inode);
    });

    test('explicitly enables automatic login startup', () async {
      await fixture.store.install();

      final before = DarwinLStat().inspect(fixture.configuration_path);

      await fixture.store.set_start_on_login(true);

      final observation = await fixture.store.inspect();

      final after = DarwinLStat().inspect(fixture.configuration_path);

      expect(observation.configuration?.start_on_login, isTrue);

      expect(after.inode, isNot(before.inode));
      expect(after.permissions, 0x180);
      expect(after.links, 1);
    });

    test('explicitly disables automatic login startup', () async {
      await fixture.store.install();

      await fixture.store.set_start_on_login(true);

      await fixture.store.set_start_on_login(false);

      final observation = await fixture.store.inspect();

      expect(observation.configuration?.start_on_login, isFalse);
    });

    test('repeated policy configuration does not replace the file', () async {
      await fixture.store.install();

      await fixture.store.set_start_on_login(true);

      final before = DarwinLStat().inspect(fixture.configuration_path);

      await fixture.store.set_start_on_login(true);

      final after = DarwinLStat().inspect(fixture.configuration_path);

      expect(after.inode, before.inode);
    });

    test('installation preserves explicitly configured startup', () async {
      await fixture.store.install();

      await fixture.store.set_start_on_login(true);

      await fixture.store.install();

      final observation = await fixture.store.inspect();

      expect(observation.configuration?.start_on_login, isTrue);
    });

    test('rejects policy changes without installed configuration', () async {
      await expectLater(
        fixture.store.set_start_on_login(true),
        throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
      );

      expect(Directory(fixture.agents_path).existsSync(), isFalse);
    });

    test('removal preserves unrelated configuration files', () async {
      await fixture.store.install();

      final unrelated = File('${fixture.agents_path}/unrelated.plist');

      unrelated.writeAsStringSync('Unrelated configuration');

      await fixture.store.uninstall();

      expect(File(fixture.configuration_path).existsSync(), isFalse);

      expect(unrelated.readAsStringSync(), 'Unrelated configuration');

      expect(Directory(fixture.agents_path).existsSync(), isTrue);
    });

    test('repeated removal is a safe no-op', () async {
      await fixture.store.install();

      await fixture.store.uninstall();

      await fixture.store.uninstall();

      final observation = await fixture.store.inspect();

      expect(observation.configuration, isNull);
    });

    test(
      'removal of absent configuration does not create directories',
      () async {
        await fixture.store.uninstall();

        expect(Directory(fixture.agents_path).existsSync(), isFalse);
      },
    );

    test('rejects symbolic LaunchAgents directories', () async {
      final target = Directory('${fixture.home}/other-agents')..createSync();

      Link(fixture.agents_path).createSync(target.path);

      await expectLater(
        fixture.store.install(),
        throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
      );

      expect(target.listSync(), isEmpty);
    });

    test('rejects symbolic configuration files', () async {
      await fixture.create_agents();

      final target = File('${fixture.home}/unrelated-file');

      target.writeAsStringSync('Original content');

      Link(fixture.configuration_path).createSync(target.path);

      await expectLater(
        fixture.store.uninstall(),
        throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
      );

      expect(target.readAsStringSync(), 'Original content');

      expect(Link(fixture.configuration_path).existsSync(), isTrue);
    });

    test('rejects multiply linked configuration files', () async {
      await fixture.store.install();

      final other = '${fixture.home}/other-configuration';

      await fixture.execute('/bin/ln', [fixture.configuration_path, other]);

      await expectLater(
        fixture.store.set_start_on_login(true),
        throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
      );

      expect(File(other).existsSync(), isTrue);

      expect(DarwinLStat().inspect(other).links, 2);
    });

    test('rejects non-owner-writable LaunchAgents directories', () async {
      await fixture.create_agents();

      await fixture.chmod(fixture.agents_path, '0770');

      await expectLater(
        fixture.store.install(),
        throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
      );

      expect(File(fixture.configuration_path).existsSync(), isFalse);
    });

    test('rejects incompatible configuration permissions', () async {
      await fixture.store.install();

      await fixture.chmod(fixture.configuration_path, '0660');

      await expectLater(
        fixture.store.inspect(),
        throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
      );

      await expectLater(
        fixture.store.uninstall(),
        throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
      );

      expect(File(fixture.configuration_path).existsSync(), isTrue);
    });

    test(
      'rejects incompatible configuration content without replacement',
      () async {
        await fixture.store.install();

        final file = File(fixture.configuration_path);

        file.writeAsStringSync('Externally modified configuration');

        await expectLater(
          fixture.store.install(),
          throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
        );

        await expectLater(
          fixture.store.set_start_on_login(true),
          throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
        );

        await expectLater(
          fixture.store.uninstall(),
          throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
        );

        expect(file.readAsStringSync(), 'Externally modified configuration');
      },
    );

    test('rejects oversized configuration content', () async {
      await fixture.store.install();

      final file = File(fixture.configuration_path);

      file.writeAsBytesSync(List<int>.filled(8192, 65));

      await expectLater(
        fixture.store.inspect(),
        throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
      );
    });

    test('accepts standard protective home directory ACL', () async {
      await fixture.execute('/bin/chmod', [
        '+a',
        'everyone deny delete',
        fixture.home,
      ]);

      try {
        await fixture.store.install();

        final observation = await fixture.store.inspect();

        expect(observation.configuration, isNotNull);

        expect(
          DarwinLStat().inspect_security(fixture.home).has_extended_acl,
          isTrue,
        );
      } finally {
        // Remove only the ACL added to this disposable fixture.
        await fixture.execute('/bin/chmod', ['-N', fixture.home]);
      }
    });

    test('rejects unsupported LaunchAgents directory ACLs', () async {
      await fixture.create_agents();

      await fixture.execute('/bin/chmod', [
        '+a',
        'everyone allow add_file',
        fixture.agents_path,
      ]);

      await expectLater(
        fixture.store.install(),
        throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
      );

      expect(File(fixture.configuration_path).existsSync(), isFalse);
    });

    test('rejects administrator execution before home resolution', () async {
      fixture.effective_uid = 0;

      await expectLater(fixture.store.inspect(), throwsStateError);

      await expectLater(fixture.store.install(), throwsStateError);

      expect(fixture.resolution_count, 0);
    });

    test('rejects unrelated effective identities', () async {
      fixture.effective_uid = fixture.user.uid + 1;

      await expectLater(fixture.store.uninstall(), throwsStateError);

      expect(fixture.resolution_count, 0);
    });

    test('does not retain successful staging resources', () async {
      await fixture.store.install();

      await fixture.store.set_start_on_login(true);

      final entries = Directory(fixture.agents_path)
          .listSync(followLinks: false);

      expect(entries.map((entry) => entry.path), [fixture.configuration_path]);
    });
  }, skip: !Platform.isMacOS);
}

/// Owns disposable native configuration resources and controlled
/// home directory resolution for one test.
final class _ConfigurationFixture {
  /// Creates a fixture backed by [root] and [user].
  _ConfigurationFixture({required this.root, required this.user})
    : effective_uid = user.uid {
    store = MacOsLaunchAgentConfigurationStore(
      user: user,
      home_directory: DarwinHomeDirectory(run: _resolve_home),
      effective_uid: () => effective_uid,
    );
  }

  /// Disposable canonical filesystem root.
  final Directory root;

  /// Native test process identity with a synthetic account name.
  final DarwinUserIdentity user;

  /// Effective native identity returned to the store.
  int effective_uid;

  /// Number of requested native home directory resolutions.
  int resolution_count = 0;

  /// Configuration store operating exclusively on fixture resources.
  late final MacOsLaunchAgentConfigurationStore store;

  /// Configured fixture home directory.
  String get home => root.path;

  /// Fixture Library directory.
  String get library_path => '$home/Library';

  /// Fixture LaunchAgents directory.
  String get agents_path => '$library_path/LaunchAgents';

  /// Managed fixture configuration pathname.
  String get configuration_path =>
      '$agents_path/${MacOsLaunchAgentConfiguration.file_name}';

  /// Establishes a disposable native home directory fixture.
  ///
  /// Returns a fixture owned by the current non-root test process.
  ///
  /// Native filesystem failures propagate.
  static Future<_ConfigurationFixture> create() async {
    final temporary = await Directory.systemTemp.createTemp(
      'rudra-agent-store-',
    );

    final root = Directory(await temporary.resolveSymbolicLinks());

    final metadata = DarwinLStat().inspect(root.path);

    final fixture = _ConfigurationFixture(
      root: root,
      user: (
        name: 'fixture',
        uid: macos_effective_uid(),
        primary_gid: metadata.gid,
      ),
    );

    Directory(fixture.library_path).createSync();

    await fixture.chmod(root.path, '0700');

    await fixture.chmod(fixture.library_path, '0700');

    return fixture;
  }

  /// Establishes a disposable LaunchAgents directory.
  Future<void> create_agents() async {
    Directory(agents_path).createSync();

    await chmod(agents_path, '0700');
  }

  /// Applies [permissions] to the disposable fixture [path].
  Future<void> chmod(String path, String permissions) {
    return execute('/bin/chmod', [permissions, path]);
  }

  /// Executes a native fixture [executable] with [arguments].
  ///
  /// Fails the test for an unsuccessful native operation.
  Future<void> execute(String executable, List<String> arguments) async {
    final result = await Process.run(executable, arguments, runInShell: false);

    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
  }

  /// Resolves the synthetic account to its disposable home directory.
  ///
  /// Validates the requested native [executable] and [arguments].
  ///
  /// Returns controlled native account output.
  Future<ProcessResult> _resolve_home(
    String executable,
    List<String> arguments,
  ) async {
    resolution_count++;

    expect(executable, '/usr/bin/dscacheutil');

    expect(arguments, ['-q', 'user', '-a', 'uid', user.uid.toString()]);

    return ProcessResult(
      123,
      0,
      'name: ${user.name}\n'
          'uid: ${user.uid}\n'
          'gid: ${user.primary_gid}\n'
          'dir: $home\n',
      '',
    );
  }

  /// Removes only the disposable test-owned filesystem resources.
  Future<void> dispose() async {
    await root.delete(recursive: true);
  }
}
