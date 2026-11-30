import 'dart:io';

import 'package:rudra_host/src/plugins/service/macos/configuration/macos_launch_agent_configuration_conflict.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:test/test.dart';

import 'fixtures/launch_agent_configuration_fixture.dart';

/// Verifies native identity and directory security independently
/// of configuration inspection and publication.
void main() {
  group('MacOsLaunchAgentDirectoryValidation', () {
    late LaunchAgentConfigurationFixture fixture;

    setUp(() async {
      fixture = await LaunchAgentConfigurationFixture.create();
    });

    tearDown(() async {
      await fixture.dispose();
    });

    test('resolves and validates the managed home', () async {
      expect(await fixture.validation.resolve_home(), fixture.home);
    });

    test('rejects administrator identity before home resolution', () async {
      fixture.effective_uid = 0;

      await expectLater(fixture.validation.resolve_home(), throwsStateError);

      expect(fixture.resolution_count, 0);
    });

    test('rejects unrelated identity during direct inspection', () {
      fixture.effective_uid = fixture.user.uid + 1;

      expect(
        () => fixture.validation.inspect_entry(fixture.home),
        throwsStateError,
      );
    });

    test('reports absent entries without creating them', () {
      expect(fixture.validation.inspect_entry(fixture.agents_path), isNull);

      expect(Directory(fixture.agents_path).existsSync(), isFalse);
    });

    test('rejects symbolic directories', () async {
      final target = Directory('${fixture.home}/other-agents')..createSync();

      Link(fixture.agents_path).createSync(target.path);

      await expectLater(
        fixture.validation.require_directory(
          fixture.agents_path,
          require_user_owner: true,
        ),
        throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
      );
    });

    test('rejects non-owner-writable directories', () async {
      await fixture.create_agents();

      await fixture.chmod(fixture.agents_path, '0770');

      await expectLater(
        fixture.validation.require_directory(
          fixture.agents_path,
          require_user_owner: true,
        ),
        throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
      );
    });

    test('accepts and preserves the protective home ACL', () async {
      await fixture.execute('/bin/chmod', [
        '+a',
        'everyone deny delete',
        fixture.home,
      ]);

      try {
        expect(await fixture.validation.resolve_home(), fixture.home);

        expect(
          DarwinLStat().inspect_security(fixture.home).has_extended_acl,
          isTrue,
        );
      } finally {
        await fixture.execute('/bin/chmod', ['-N', fixture.home]);
      }
    });

    test(
      'rejects unsupported ACLs even on protective ACL boundaries',
      () async {
        await fixture.execute('/bin/chmod', [
          '+a',
          'everyone allow add_file',
          fixture.home,
        ]);

        try {
          await expectLater(
            fixture.validation.resolve_home(),
            throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
          );
        } finally {
          await fixture.execute('/bin/chmod', ['-N', fixture.home]);
        }
      },
    );

    test('rejects protective ACLs where they are not permitted', () async {
      await fixture.create_agents();

      await fixture.execute('/bin/chmod', [
        '+a',
        'everyone deny delete',
        fixture.agents_path,
      ]);

      try {
        await expectLater(
          fixture.validation.require_directory(
            fixture.agents_path,
            require_user_owner: true,
          ),
          throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
        );
      } finally {
        await fixture.execute('/bin/chmod', ['-N', fixture.agents_path]);
      }
    });
  }, skip: !Platform.isMacOS);
}
