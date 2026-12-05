import 'dart:io';
import 'dart:isolate';

import 'package:rudra_cli/rudra_cli.dart';
import 'package:test/test.dart';

/// Verifies compile-time command visibility and native entrypoint dispatch in
/// both profiles.
void main() {
  late Directory repo;
  late String entrypoint;
  late String packages;

  setUpAll(() async {
    final library = await Isolate.resolvePackageUri(
      Uri.parse('package:rudra_cli/rudra_cli.dart'),
    );
    final cli = File.fromUri(library!).parent.parent;
    repo = cli.parent.parent;
    entrypoint = '${cli.path}/bin/rudra.dart';
    packages = File.fromUri((await Isolate.packageConfig)!).path;
  });

  // These commands do not call native assets. Invoke the VM directly so
  // profile probes do not rewrite the native asset manifest used by host tests.
  Future<ProcessResult> run(
    List<String> arguments, {
    bool development = false,
    Directory? working_directory,
    Map<String, String>? environment,
  }) => Process.run(
    Platform.resolvedExecutable,
    [
      '--disable-dart-dev',
      '--packages=$packages',
      if (development) '-Drudra.development=true',
      entrypoint,
      ...arguments,
    ],
    workingDirectory: (working_directory ?? repo).path,
    environment: environment,
  );

  test(
    'the development build registers both product and development features',
    () async {
      final result = await run(['--help'], development: true);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      for (final command in [
        'about',
        'host',
        'ls',
        'check',
        'verify',
        'flow',
        'playground',
      ]) {
        expect(
          result.stdout,
          contains(RegExp('^  $command +', multiLine: true)),
        );
      }
    },
  );

  test(
    'production runs outside the checkout and rejects runtime opt-ins',
    () async {
      final directory = await Directory.systemTemp.createTemp('rudra-profile-');
      addTearDown(() => directory.delete(recursive: true));

      final help = await run(['--help'], working_directory: directory);
      expect(help.exitCode, 0, reason: '${help.stderr}');
      expect(help.stdout, contains('  about '));
      for (final command in ['check', 'verify', 'flow', 'playground']) {
        expect(
          help.stdout,
          isNot(contains(RegExp('^  $command +', multiLine: true))),
        );
      }
      expect(await directory.list().isEmpty, isTrue);

      final rejected = await run(
        ['playground'],
        working_directory: directory,
        environment: {'rudra.development': 'true', 'RUDRA_DEVELOPMENT': 'true'},
      );
      expect(rejected.exitCode, RudraExitCode.invalid_usage.value);
      expect(
        rejected.stderr,
        contains('Could not find a command named "playground"'),
      );
      final flag = await run([
        '--development',
        'playground',
      ], working_directory: directory);
      expect(flag.exitCode, RudraExitCode.invalid_usage.value);

      final development = await run(
        ['--help'],
        development: true,
        working_directory: directory,
      );
      expect(development.exitCode, RudraExitCode.missing_input.value);
      expect(development.stderr, contains('must run from the repository root'));
    },
  );

  test('both profiles dispatch the native internal entrypoint before repository validation', () async {
    final directory = await Directory.systemTemp.createTemp(
      'rudra-entrypoint-',
    );
    addTearDown(() => directory.delete(recursive: true));

    for (final development in [false, true]) {
      final result = await run(
        ['_host-login', 'status'],
        development: development,
        working_directory: directory,
      );
      expect(result.exitCode, RudraExitCode.software_error.value);
      expect(
        result.stderr,
        contains(
          'Service Management requires the installed Rudra application.',
        ),
      );
    }
  }, skip: !Platform.isMacOS);
}
