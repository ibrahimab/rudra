import 'dart:io';

import 'package:rudra_host/src/plugins/service/macos/configuration/macos_launch_agent_configuration_conflict.dart';
import 'package:rudra_host/src/plugins/service/macos/macos_launch_agent_configuration.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:test/test.dart';

import 'fixtures/launch_agent_configuration_fixture.dart';

/// Verifies explicit configuration filesystem mutations independently
/// of the higher-level configuration store.
void main() {
  group('MacOsLaunchAgentConfigurationWriter', () {
    late LaunchAgentConfigurationFixture fixture;

    setUp(() async {
      fixture = await LaunchAgentConfigurationFixture.create();
    });

    tearDown(() async {
      await fixture.dispose();
    });

    test('establishes a missing private LaunchAgents directory', () async {
      final before = await fixture.inspector.inspect();

      final after = await fixture.writer.create_directory(before);

      expect(after.directory, isNotNull);
      expect(after.directory?.permissions, 0x1C0);
      expect(after.directory?.uid, fixture.user.uid);
      expect(after.configuration, isNull);

      expect(Directory(fixture.agents_path).listSync(), isEmpty);
    });

    test(
      'rejects a directory created after the supplied observation',
      () async {
        final before = await fixture.inspector.inspect();

        await fixture.create_agents();

        final original = DarwinLStat().inspect(fixture.agents_path);

        await expectLater(
          fixture.writer.create_directory(before),
          throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
        );

        final current = DarwinLStat().inspect(fixture.agents_path);

        expect(current.inode, original.inode);
      },
    );

    test('publishes canonical private configuration', () async {
      await fixture.create_agents();

      final before = await fixture.inspector.inspect();

      const configuration = MacOsLaunchAgentConfiguration();

      await fixture.writer.publish(
        before: before,
        configuration: configuration,
      );

      final after = await fixture.inspector.inspect();

      expect(after.configuration?.start_on_login, isFalse);
      expect(after.file?.permissions, 0x180);
      expect(after.file?.links, 1);

      expect(
        File(fixture.configuration_path).readAsStringSync(),
        configuration.render(),
      );

      expect(
        Directory(fixture.agents_path).listSync().map((entry) => entry.path),
        [fixture.configuration_path],
      );
    });

    test('rejects publication without an established directory', () async {
      final before = await fixture.inspector.inspect();

      await expectLater(
        fixture.writer.publish(
          before: before,
          configuration: const MacOsLaunchAgentConfiguration(),
        ),
        throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
      );

      expect(Directory(fixture.agents_path).existsSync(), isFalse);
    });

    test('replaces only the observed recognized configuration', () async {
      await fixture.create_agents();

      await fixture.write_configuration();

      final before = await fixture.inspector.inspect();

      const configuration = MacOsLaunchAgentConfiguration(start_on_login: true);

      await fixture.writer.publish(
        before: before,
        configuration: configuration,
      );

      final after = await fixture.inspector.inspect();

      expect(after.configuration?.start_on_login, isTrue);
      expect(after.file?.inode, isNot(before.file?.inode));
      expect(after.file?.permissions, 0x180);
      expect(after.file?.links, 1);

      expect(
        Directory(fixture.agents_path).listSync().map((entry) => entry.path),
        [fixture.configuration_path],
      );
    });

    test(
      'rejects stale configuration before preparing staging resources',
      () async {
        await fixture.create_agents();

        await fixture.write_configuration();

        final before = await fixture.inspector.inspect();

        await fixture.write_configuration(start_on_login: true);

        await expectLater(
          fixture.writer.publish(
            before: before,
            configuration: const MacOsLaunchAgentConfiguration(),
          ),
          throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
        );

        final after = await fixture.inspector.inspect();

        expect(after.configuration?.start_on_login, isTrue);

        expect(
          Directory(fixture.agents_path).listSync().map((entry) => entry.path),
          [fixture.configuration_path],
        );
      },
    );

    test(
      'cleans private staging when publication revalidation fails',
      () async {
        await fixture.create_agents();

        final before = await fixture.inspector.inspect();

        final initial_resolution_count = fixture.resolution_count;

        fixture.on_resolve = () async {
          // The first resolution validates the supplied snapshot
          // before staging. The second occurs after preparation,
          // immediately before publication.
          if (fixture.resolution_count == initial_resolution_count + 2) {
            await fixture.write_configuration(start_on_login: true);
          }
        };

        try {
          await expectLater(
            fixture.writer.publish(
              before: before,
              configuration: const MacOsLaunchAgentConfiguration(),
            ),
            throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
          );
        } finally {
          fixture.on_resolve = null;
        }

        final after = await fixture.inspector.inspect();

        expect(after.configuration?.start_on_login, isTrue);

        // The independently established configuration survives.
        // Only the writer's private staging resources are removed.
        expect(
          Directory(fixture.agents_path).listSync().map((entry) => entry.path),
          [fixture.configuration_path],
        );
      },
    );

    test('removes only the observed managed configuration', () async {
      await fixture.create_agents();

      await fixture.write_configuration();

      final unrelated = File('${fixture.agents_path}/unrelated.plist')
        ..writeAsStringSync('Unrelated content');

      final before = await fixture.inspector.inspect();

      await fixture.writer.remove(before);

      final after = await fixture.inspector.inspect();

      expect(after.directory, isNotNull);
      expect(after.file, isNull);
      expect(after.configuration, isNull);

      expect(unrelated.readAsStringSync(), 'Unrelated content');
    });

    test('rejects removal of replaced configuration', () async {
      await fixture.create_agents();

      await fixture.write_configuration();

      final before = await fixture.inspector.inspect();

      File(fixture.configuration_path)
          .renameSync('${fixture.home}/original-configuration');

      await fixture.write_configuration();

      await expectLater(
        fixture.writer.remove(before),
        throwsA(isA<MacOsLaunchAgentConfigurationConflict>()),
      );

      final after = await fixture.inspector.inspect();

      expect(after.configuration, isNotNull);
      expect(after.file?.inode, isNot(before.file?.inode));

      expect(
        File('${fixture.home}/original-configuration').existsSync(),
        isTrue,
      );
    });
  }, skip: !Platform.isMacOS);
}
