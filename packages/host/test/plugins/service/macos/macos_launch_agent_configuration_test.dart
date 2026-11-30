import 'dart:io';

import 'package:rudra_host/src/plugins/service/macos/macos_launch_agent_configuration.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:test/test.dart';

/// Verifies the managed Rudra LaunchAgent configuration.
///
/// Native property list validation uses disposable filesystem fixtures.
/// No test registers or activates an operating-system service.
void main() {
  group('MacOsLaunchAgentConfiguration', () {
    test('uses the established product service identifier', () {
      expect(MacOsLaunchAgentConfiguration.label, 'nl.ingeniousdev.rudra.host');

      expect(
        MacOsLaunchAgentConfiguration.file_name,
        'nl.ingeniousdev.rudra.host.plist',
      );
    });

    test('uses the installed production executable', () {
      const configuration = MacOsLaunchAgentConfiguration();

      expect(
        MacOsLaunchAgentConfiguration.executable_path,
        MacOsResourceLayout.executable_path,
      );

      expect(
        configuration.render(),
        contains('<string>${MacOsResourceLayout.executable_path}</string>'),
      );
    });

    test('executes the existing foreground host runtime', () {
      const configuration = MacOsLaunchAgentConfiguration();

      expect(
        configuration.render(),
        contains(
          '<string>host</string>\n'
          '        <string>start</string>\n'
          '        <string>--foreground</string>',
        ),
      );
    });

    test('disables automatic startup by default', () {
      const configuration = MacOsLaunchAgentConfiguration();

      expect(configuration.start_on_login, isFalse);

      expect(
        configuration.render(),
        contains('<key>RunAtLoad</key>\n    <false/>'),
      );
    });

    test('supports explicitly configured automatic startup', () {
      const configuration = MacOsLaunchAgentConfiguration(start_on_login: true);

      expect(configuration.start_on_login, isTrue);

      expect(
        configuration.render(),
        contains('<key>RunAtLoad</key>\n    <true/>'),
      );
    });

    test('does not enable automatic process restart', () {
      for (final enabled in [false, true]) {
        final configuration = MacOsLaunchAgentConfiguration(
          start_on_login: enabled,
        );

        expect(
          configuration.render(),
          contains('<key>KeepAlive</key>\n    <false/>'),
        );
      }
    });

    test('preserves the shared database creation mask', () {
      const configuration = MacOsLaunchAgentConfiguration();

      expect(MacOsLaunchAgentConfiguration.creation_mask, 7);

      expect(
        configuration.render(),
        contains('<key>Umask</key>\n    <integer>7</integer>'),
      );
    });

    test('does not specify a different execution identity', () {
      const configuration = MacOsLaunchAgentConfiguration();

      final content = configuration.render();

      expect(content, isNot(contains('<key>UserName</key>')));
      expect(content, isNot(contains('<key>GroupName</key>')));
    });

    test('renders deterministic configuration content', () {
      const first = MacOsLaunchAgentConfiguration();
      const second = MacOsLaunchAgentConfiguration();

      expect(first.render(), second.render());
      expect(first.render(), first.render());
    });

    test('recognizes both supported canonical configurations', () {
      for (final enabled in [false, true]) {
        final configuration = MacOsLaunchAgentConfiguration(
          start_on_login: enabled,
        );

        final recognized = MacOsLaunchAgentConfiguration.recognize(
          configuration.render(),
        );

        expect(recognized, isNotNull);
        expect(recognized?.start_on_login, enabled);
        expect(recognized?.render(), configuration.render());
      }
    });

    test('rejects incompatible service labels', () {
      const configuration = MacOsLaunchAgentConfiguration();

      final content = configuration.render().replaceFirst(
        MacOsLaunchAgentConfiguration.label,
        'nl.ingeniousdev.other.host',
      );

      expect(MacOsLaunchAgentConfiguration.recognize(content), isNull);
    });

    test('rejects incompatible executable paths', () {
      const configuration = MacOsLaunchAgentConfiguration();

      final content = configuration.render().replaceFirst(
        MacOsLaunchAgentConfiguration.executable_path,
        '/usr/local/bin/other',
      );

      expect(MacOsLaunchAgentConfiguration.recognize(content), isNull);
    });

    test('rejects incompatible execution arguments', () {
      const configuration = MacOsLaunchAgentConfiguration();

      final content = configuration.render().replaceFirst(
        '<string>--foreground</string>',
        '<string>--other</string>',
      );

      expect(MacOsLaunchAgentConfiguration.recognize(content), isNull);
    });

    test('rejects externally enabled automatic restart', () {
      const configuration = MacOsLaunchAgentConfiguration();

      final content = configuration.render().replaceFirst(
        '<key>KeepAlive</key>\n    <false/>',
        '<key>KeepAlive</key>\n    <true/>',
      );

      expect(MacOsLaunchAgentConfiguration.recognize(content), isNull);
    });

    test('rejects externally modified permission policy', () {
      const configuration = MacOsLaunchAgentConfiguration();

      final content = configuration.render().replaceFirst(
        '<integer>7</integer>',
        '<integer>0</integer>',
      );

      expect(MacOsLaunchAgentConfiguration.recognize(content), isNull);
    });

    test('rejects noncanonical configuration content', () {
      const configuration = MacOsLaunchAgentConfiguration();

      for (final content in [
        '',
        '<plist/>',
        '${configuration.render()}\n',
        configuration.render().replaceAll('    ', '  '),
      ]) {
        expect(MacOsLaunchAgentConfiguration.recognize(content), isNull);
      }
    });

    test(
      'both canonical configurations pass native plist validation',
      () async {
        final directory = await Directory.systemTemp.createTemp(
          'rudra-launch-agent-',
        );

        try {
          for (final enabled in [false, true]) {
            final configuration = MacOsLaunchAgentConfiguration(
              start_on_login: enabled,
            );

            final file = File('${directory.path}/configuration-$enabled.plist');

            await file.writeAsString(configuration.render());

            final result = await Process.run('/usr/bin/plutil', [
              '-lint',
              '--',
              file.path,
            ], runInShell: false);

            expect(
              result.exitCode,
              0,
              reason: '${result.stdout}\n${result.stderr}',
            );
          }
        } finally {
          await directory.delete(recursive: true);
        }
      },
      skip: !Platform.isMacOS,
    );
  });
}
