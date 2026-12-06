import 'dart:io';

import 'package:rudra_host/src/plugins/service/macos/configuration/macos_launch_agent_directory_validation.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:test/test.dart';

/// Owns disposable native LaunchAgent configuration test resources.
///
/// Substitutes native account resolution while retaining real
/// filesystem ownership, permissions, ACLs and resource identities.
///
/// No fixture accesses the actual user's LaunchAgents directory.
///
/// Use the fixture to set up a temporary login configuration directory and
/// check its validation.
///
/// Example:
/// ```dart
/// final fixture = await LaunchAgentConfigurationFixture.create();
/// try {
///   await fixture.create_agents();
///   final home = await fixture.validation.resolve_home();
///   assert(home == fixture.home);
/// } finally {
///   await fixture.dispose();
/// }
/// ```
final class LaunchAgentConfigurationFixture {
  /// Creates a fixture backed by [root] and [user].
  LaunchAgentConfigurationFixture._({required this.root, required this.user})
    : effective_uid = user.uid {
    validation = MacOsLaunchAgentDirectoryValidation(
      user: user,
      home_directory: DarwinHomeDirectory(run: _resolve_home),
      effective_uid: () => effective_uid,
    );
  }

  /// Disposable canonical filesystem root.
  final Directory root;

  /// Native test process identity with a synthetic account name.
  final DarwinUserIdentity user;

  /// Effective native identity returned to the collaborators.
  int effective_uid;

  /// Number of requested native home directory resolutions.
  int resolution_count = 0;

  /// Optional callback invoked during controlled home resolution.
  ///
  /// Allows tests to introduce resource changes at a known
  /// inspection boundary.
  Future<void> Function()? on_resolve;

  /// Independently testable directory validation capability.
  late final MacOsLaunchAgentDirectoryValidation validation;

  /// Configured disposable home directory.
  String get home => root.path;

  /// Disposable Library directory.
  String get library_path => '$home/Library';

  /// Disposable LaunchAgents directory.
  String get agents_path => '$library_path/LaunchAgents';

  /// Establishes a disposable native home directory fixture.
  ///
  /// Returns a fixture owned by the current non-root test process.
  ///
  /// Native filesystem failures propagate.
  static Future<LaunchAgentConfigurationFixture> create() async {
    final temporary = await Directory.systemTemp.createTemp(
      'rudra-agent-component-',
    );

    final root = Directory(await temporary.resolveSymbolicLinks());

    try {
      final metadata = DarwinLStat().inspect(root.path);

      final fixture = LaunchAgentConfigurationFixture._(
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
    } catch (_) {
      await root.delete(recursive: true);

      rethrow;
    }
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

    final callback = on_resolve;

    if (callback != null) {
      await callback();
    }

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
