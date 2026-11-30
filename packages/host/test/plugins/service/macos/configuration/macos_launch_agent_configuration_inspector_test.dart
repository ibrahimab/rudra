import 'dart:io';

import 'package:rudra_host/src/plugins/service/macos/configuration/macos_launch_agent_configuration_conflict.dart';
import 'package:test/test.dart';

import 'fixtures/launch_agent_configuration_fixture.dart';

/// Verifies read-only configuration observation and consistency
/// validation independently of the configuration writer.
void main() {
  group('MacOsLaunchAgentConfigurationInspector', () {
    late LaunchAgentConfigurationFixture fixture;

    setUp(() async {
      fixture = await LaunchAgentConfigurationFixture.create();
    });

    tearDown(() async {
      await fixture.dispose();
    });

    test(
      'distinguishes an absent directory from installed configuration',
      () async {
        final observation = await fixture.inspector.inspect();

        expect(observation.path, fixture.configuration_path);
        expect(observation.directory, isNull);
        expect(observation.file, isNull);
        expect(observation.configuration, isNull);
      },
    );

    test('distinguishes an existing directory from an absent file', () async {
      await fixture.create_agents();

      final observation = await fixture.inspector.inspect();

      expect(observation.directory, isNotNull);
      expect(observation.file, isNull);
      expect(observation.configuration, isNull);
    });

    test(
      'recognizes canonical configuration and native file identity',
      () async {
        await fixture.create_agents();

        await fixture.write_configuration(start_on_login: true);

        final observation = await fixture.inspector.inspect();

        expect(observation.directory, isNotNull);
        expect(observation.file, isNotNull);
        expect(observation.file?.uid, fixture.user.uid);
        expect(observation.file?.permissions, 0x180);
        expect(observation.file?.links, 1);
        expect(observation.configuration?.start_on_login, isTrue);
      },
    );

    test('rejects unrecognized configuration content', () async {
      await fixture.create_agents();

      await fixture.write_configuration();

      File(fixture.configuration_path)
          .writeAsStringSync('Unrecognized configuration');

      await expectLater(
        fixture.inspector.inspect(),
        throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
      );
    });

    test('rejects symbolic configuration files', () async {
      await fixture.create_agents();

      final target = File('${fixture.home}/other-configuration')
        ..writeAsStringSync('Unrelated content');

      Link(fixture.configuration_path).createSync(target.path);

      await expectLater(
        fixture.inspector.inspect(),
        throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
      );

      expect(target.readAsStringSync(), 'Unrelated content');
    });

    test('rejects multiply linked configuration files', () async {
      await fixture.create_agents();

      await fixture.write_configuration();

      await fixture.execute('/bin/ln', [
        fixture.configuration_path,
        '${fixture.home}/other-configuration',
      ]);

      await expectLater(
        fixture.inspector.inspect(),
        throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
      );
    });

    test('accepts matching absent directory observations', () async {
      final before = await fixture.inspector.inspect();

      final current = await fixture.inspector.inspect();

      expect(
        () => fixture.inspector.require_unchanged(before, current),
        returnsNormally,
      );
    });

    test('rejects a directory established after observation', () async {
      final before = await fixture.inspector.inspect();

      await fixture.create_agents();

      final current = await fixture.inspector.inspect();

      expect(
        () => fixture.inspector.require_unchanged(before, current),
        throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
      );
    });

    test('rejects configuration policy changed after observation', () async {
      await fixture.create_agents();

      await fixture.write_configuration();

      final before = await fixture.inspector.inspect();

      await fixture.write_configuration(start_on_login: true);

      final current = await fixture.inspector.inspect();

      expect(
        () => fixture.inspector.require_unchanged(before, current),
        throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
      );
    });

    test(
      'rejects equivalent configuration with replaced file identity',
      () async {
        await fixture.create_agents();

        await fixture.write_configuration();

        final before = await fixture.inspector.inspect();

        // Retain the original inode so the replacement cannot
        // immediately reuse its filesystem identity.
        File(fixture.configuration_path)
            .renameSync('${fixture.home}/original-configuration');

        await fixture.write_configuration();

        final current = await fixture.inspector.inspect();

        expect(current.file?.inode, isNot(before.file?.inode));

        expect(
          () => fixture.inspector.require_unchanged(before, current),
          throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
        );
      },
    );

    test('rejects a replaced LaunchAgents directory', () async {
      await fixture.create_agents();

      final before = await fixture.inspector.inspect();

      Directory(fixture.agents_path)
          .renameSync('${fixture.home}/original-agents');

      await fixture.create_agents();

      final current = await fixture.inspector.inspect();

      expect(current.directory?.inode, isNot(before.directory?.inode));

      expect(
        () => fixture.inspector.require_unchanged(before, current),
        throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
      );
    });
  }, skip: !Platform.isMacOS);
}
