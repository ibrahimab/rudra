import 'dart:io';

import 'package:rudra_cli/rudra_cli.dart';
import 'package:rudra_cli/src/features/playground/cli/playground_cli_module.dart';
import 'package:test/test.dart';

/// Exercises ranking, cancellation and reporting for the development
/// largest-files command.
void main() {
  group('Largest-files playground', () {
    test('ranks native files and renders the analytical report', () async {
      final directory = await Directory.systemTemp.createTemp(
        'rudra-analysis-',
      );

      addTearDown(() => directory.delete(recursive: true));

      final base = directory.resolveSymbolicLinksSync();

      await File('$base/small.bin').writeAsBytes(List.filled(128, 0));

      await File('$base/large.bin').writeAsBytes(List.filled(4096, 0));

      await File('$base/medium.bin').writeAsBytes(List.filled(1024, 0));

      final output = StringBuffer();

      final status = await run_playground([
        'playground',
        'largest-files',
        '--limit',
        '2',
        base,
      ], output: output);

      final report = output.toString();

      expect(status, RudraExitCode.success.value);

      expect(report, contains('TRAVERSAL RESULT'));
      expect(report, contains('ANALYSIS REPORT'));
      expect(report, contains('Analytical completeness'));
      expect(report, contains('LARGEST FILES (LOGICAL SIZE)'));

      expect(report, contains('large.bin'));
      expect(report, contains('medium.bin'));
      expect(report, isNot(contains('small.bin')));

      expect(
        report.indexOf('large.bin'),
        lessThan(report.indexOf('medium.bin')),
      );

      expect(
        report,
        contains('Observed sizes do not represent reclaimable disk space.'),
      );

      expect(report, isNot(contains('\x1b')));
    }, skip: !Platform.isMacOS);

    test('accepts a regular-file root', () async {
      final directory = await Directory.systemTemp.createTemp(
        'rudra-analysis-file-',
      );

      addTearDown(() => directory.delete(recursive: true));

      final base = directory.resolveSymbolicLinksSync();

      final file = File('$base/example.bin');

      await file.writeAsBytes(List.filled(1024, 0));

      final output = StringBuffer();

      final status = await run_playground([
        'playground',
        'largest-files',
        file.path,
      ], output: output);

      expect(status, RudraExitCode.success.value);
      expect(output.toString(), contains('example.bin'));
    }, skip: !Platform.isMacOS);

    test('accepts an empty directory', () async {
      final directory = await Directory.systemTemp.createTemp(
        'rudra-analysis-empty-',
      );

      addTearDown(() => directory.delete(recursive: true));

      final output = StringBuffer();

      final status = await run_playground([
        'playground',
        'largest-files',
        directory.resolveSymbolicLinksSync(),
      ], output: output);

      expect(status, RudraExitCode.success.value);

      expect(output.toString(), contains('No eligible regular files.'));
    }, skip: !Platform.isMacOS);

    test('rejects a missing filesystem path', () async {
      final status = await run_playground(['playground', 'largest-files']);

      expect(status, RudraExitCode.invalid_usage.value);
    });

    test('rejects multiple filesystem paths', () async {
      final status = await run_playground([
        'playground',
        'largest-files',
        '/first',
        '/second',
      ]);

      expect(status, RudraExitCode.invalid_usage.value);
    });

    test('rejects relative filesystem paths', () async {
      final status = await run_playground([
        'playground',
        'largest-files',
        'relative/path',
      ]);

      expect(status, RudraExitCode.invalid_usage.value);
    });

    for (final limit in ['0', '-1', 'invalid']) {
      test('rejects invalid candidate limit $limit', () async {
        final status = await run_playground([
          'playground',
          'largest-files',
          '--limit=$limit',
          '/workspace',
        ]);

        expect(status, RudraExitCode.invalid_usage.value);
      });
    }

    test('production excludes the entire playground branch', () async {
      final cli = RudraCli(
        profile: CliBuildProfile.production,
        error_output: StringBuffer(),
      )..register_module(PlaygroundCliModule(StringBuffer()));

      expect(cli.command_names, isNot(contains('playground')));

      final status = await cli.run([
        'playground',
        'largest-files',
        '/workspace',
      ]);

      expect(status, RudraExitCode.invalid_usage.value);
    });
  });
}

/// Executes one playground invocation using [arguments].
///
/// [output] optionally receives the formatted experiment report.
///
/// Returns the CLI's typed process exit status.
///
/// Each invocation owns an independent development CLI instance.
Future<int> run_playground(List<String> arguments, {StringBuffer? output}) {
  final cli = RudraCli(
    profile: CliBuildProfile.development,
    error_output: StringBuffer(),
  )..register_module(PlaygroundCliModule(output ?? StringBuffer()));

  return cli.run(arguments);
}
