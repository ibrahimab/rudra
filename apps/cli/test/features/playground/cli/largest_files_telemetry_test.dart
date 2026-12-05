import 'dart:io';

import 'package:rudra_cli/rudra_cli.dart';
import 'package:rudra_cli/src/features/playground/cli/playground_cli_module.dart';
import 'package:test/test.dart';

/// Checks that the development experiment reports terminal telemetry with its
/// analytical result.
void main() {
  test(
    'largest-files playground presents terminal telemetry before its report',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'rudra-telemetry-',
      );

      addTearDown(() => directory.delete(recursive: true));

      final base = directory.resolveSymbolicLinksSync();

      await File('$base/large.bin').writeAsBytes(List.filled(4096, 0));

      await File('$base/small.bin').writeAsBytes(List.filled(1024, 0));

      final output = StringBuffer();

      final cli = RudraCli(
        profile: CliBuildProfile.development,
        error_output: StringBuffer(),
      )..register_module(PlaygroundCliModule(output));

      final status = await cli.run([
        'playground',
        'largest-files',
        '--limit',
        '1',
        base,
      ]);

      final result = output.toString();

      expect(status, RudraExitCode.success.value);

      expect(result, contains('EXECUTION TELEMETRY'));
      expect(result, contains('Status: COMPLETED'));
      expect(result, contains('Observed entries: 3'));
      expect(result, contains('Regular files: 2'));
      expect(result, contains('Directories observed: 1'));
      expect(result, contains('Logical bytes observed: 5.00 KiB'));
      expect(result, contains('Inspection issues: 0'));

      expect(
        result.indexOf('EXECUTION TELEMETRY'),
        lessThan(result.indexOf('TRAVERSAL RESULT')),
      );

      expect(
        result.indexOf('TRAVERSAL RESULT'),
        lessThan(result.indexOf('ANALYSIS REPORT')),
      );

      expect(result, contains('large.bin'));
      expect(result, isNot(contains('small.bin')));
      expect(result, isNot(contains('\x1b')));
      expect(result, isNot(contains('Status: ACTIVE')));
    },
    skip: !Platform.isMacOS,
  );
}
