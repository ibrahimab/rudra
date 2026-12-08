import 'dart:io';

import 'package:rudra_host/rudra_host.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:test/test.dart';

/// Checks the macOS Settings handoff without launching a GUI in the test suite.
void main() {
  const versions = {
    '27.0': 'com.apple.settings.PrivacySecurity.extension',
    '13.0': 'com.apple.settings.PrivacySecurity.extension',
    '12.7.6': 'com.apple.preference.security',
  };
  final skipped = !Platform.isMacOS || macos_effective_uid() == 0;

  for (final version in versions.entries) {
    test('targets Full Disk Access on macOS ${version.key}', () async {
      final calls = <(String, List<String>)>[];
      final opened = await open_macos_host_access_settings(
        run: (executable, arguments) async {
          calls.add((executable, arguments));
          final output = executable == '/usr/bin/sw_vers'
              ? '${version.key}\n'
              : '';
          return ProcessResult(0, 0, output, '');
        },
      );

      expect(opened, isTrue);
      expect(calls.map((call) => call.$1), [
        '/usr/bin/sw_vers',
        '/usr/bin/open',
      ]);
      expect(calls.first.$2, ['-productVersion']);
      expect(calls.last.$2, [
        'x-apple.systempreferences:${version.value}?Privacy_AllFiles',
      ]);
    }, skip: skipped);
  }

  test('reports a rejected pane URL for manual setup', () async {
    final opened = await open_macos_host_access_settings(
      run: (executable, arguments) async => executable == '/usr/bin/sw_vers'
          ? ProcessResult(0, 0, '27.0\n', '')
          : ProcessResult(0, 1, '', 'Cannot open pane.'),
    );

    expect(opened, isFalse);
  }, skip: skipped);
}
