import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:test/test.dart';

/// Verifies native home directory resolution using isolated subprocesses.
void main() {
  const DarwinUserIdentity user = (name: 'alice', uid: 501, primary_gid: 20);

  late _HomeDirectoryFixture fixture;
  late DarwinHomeDirectory resolver;

  setUp(() {
    fixture = _HomeDirectoryFixture();

    resolver = DarwinHomeDirectory(run: fixture.run);
  });

  group('DarwinHomeDirectory', () {
    test('construction performs no native operations', () {
      expect(fixture.commands, isEmpty);
    });

    test('resolves the configured native home directory', () async {
      expect(await resolver.resolve(user), '/Users/alice');

      expect(fixture.commands.single.executable, '/usr/bin/dscacheutil');

      expect(fixture.commands.single.arguments, [
        '-q',
        'user',
        '-a',
        'uid',
        '501',
      ]);
    });

    test('does not assume the conventional Users directory', () async {
      fixture.home = '/Volumes/UserData/alice';

      expect(await resolver.resolve(user), '/Volumes/UserData/alice');
    });

    test('preserves spaces within configured home directories', () async {
      fixture.home = '/Volumes/User Data/alice';

      expect(await resolver.resolve(user), '/Volumes/User Data/alice');
    });

    test('rejects root identity before native execution', () async {
      await expectLater(
        resolver.resolve((name: 'root', uid: 0, primary_gid: 0)),
        throwsA(isA<DarwinDirectoryServicesException>()),
      );

      expect(fixture.commands, isEmpty);
    });

    test('rejects inconsistent account names', () async {
      fixture.name = 'bob';

      await expectLater(
        resolver.resolve(user),
        throwsA(isA<DarwinDirectoryServicesException>()),
      );
    });

    test('rejects inconsistent native user identifiers', () async {
      fixture.uid = 502;

      await expectLater(
        resolver.resolve(user),
        throwsA(isA<DarwinDirectoryServicesException>()),
      );
    });

    test('rejects inconsistent primary group identifiers', () async {
      fixture.gid = 80;

      await expectLater(
        resolver.resolve(user),
        throwsA(isA<DarwinDirectoryServicesException>()),
      );
    });

    test('rejects missing native account records', () async {
      fixture.output = '';

      await expectLater(
        resolver.resolve(user),
        throwsA(isA<DarwinDirectoryServicesException>()),
      );
    });

    test('rejects duplicate home directory attributes', () async {
      fixture.additional_output = 'dir: /Users/other';

      await expectLater(
        resolver.resolve(user),
        throwsA(isA<DarwinDirectoryServicesException>()),
      );
    });

    test('rejects ambiguous account records', () async {
      fixture.additional_output = 'name: bob\nuid: 502';

      await expectLater(
        resolver.resolve(user),
        throwsA(isA<DarwinDirectoryServicesException>()),
      );
    });

    test('rejects unsafe or ambiguous configured paths', () async {
      for (final home in [
        '',
        '/',
        'Users/alice',
        '/Users/../alice',
        '/Users/./alice',
        '/Users//alice',
        '/Users/alice/',
        '/Users/alice\u0000',
        '/Users/alice\tother',
        '/Users/alice\r',
        '/Users/alice ',
      ]) {
        fixture.home = home;

        await expectLater(
          resolver.resolve(user),
          throwsA(isA<DarwinDirectoryServicesException>()),
          reason: 'Unexpected acceptance of path: $home',
        );
      }
    });

    test('rejects unsuccessful native account queries', () async {
      fixture.exit_code = 1;

      await expectLater(
        resolver.resolve(user),
        throwsA(isA<DarwinDirectoryServicesException>()),
      );
    });

    test('propagates native process execution failures', () async {
      final failure = ProcessException('/usr/bin/dscacheutil', const [
        '-q',
        'user',
        '-a',
        'uid',
        '501',
      ], 'Unable to execute native command.');

      fixture.failure = failure;

      await expectLater(resolver.resolve(user), throwsA(same(failure)));
    });
  });
}

/// Supplies controlled native account directory observations.
final class _HomeDirectoryFixture {
  /// Native account name returned by the query.
  String name = 'alice';

  /// Native account UID returned by the query.
  int uid = 501;

  /// Native primary GID returned by the query.
  int gid = 20;

  /// Configured native home directory.
  String home = '/Users/alice';

  /// Optional replacement for the complete native output.
  String? output;

  /// Additional native output appended to the account record.
  String additional_output = '';

  /// Exit status returned by the native subprocess.
  int exit_code = 0;

  /// Optional native process execution failure.
  Object? failure;

  /// Attempted native subprocess invocations.
  final commands = <({String executable, List<String> arguments})>[];

  /// Executes an isolated native account query.
  ///
  /// Records [executable] and [arguments].
  ///
  /// Returns the controlled process result or propagates [failure].
  Future<ProcessResult> run(String executable, List<String> arguments) async {
    commands.add((
      executable: executable,
      arguments: List<String>.unmodifiable(arguments),
    ));

    final error = failure;

    if (error != null) {
      throw error;
    }

    final record =
        output ??
        'name: $name\n'
            'password: ********\n'
            'uid: $uid\n'
            'gid: $gid\n'
            'dir: $home\n'
            'shell: /bin/zsh\n'
            '$additional_output';

    return ProcessResult(
      123,
      exit_code,
      record,
      exit_code == 0 ? '' : 'Native account query failed.',
    );
  }
}
