import 'dart:io';

import 'package:rudra_cli/src/features/dev_tools/application/dev_tasks.dart';
import 'package:test/test.dart';

/// Verifies that an isolated development task forwards both child streams.
void main() {
  test(
    'formatter progress and syntax diagnostics reach separate sinks',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'rudra-format-test-',
      );
      addTearDown(() => directory.delete(recursive: true));

      final output = StringBuffer();
      final errors = StringBuffer();
      final tasks = DevTasks(
        directory,
        command_contributions: () => [],
        output: output,
        error_output: errors,
      );

      // Real Dart formatting exercises both streams without running a workspace
      // check or modifying any of the checkout's source files.
      await File('${directory.path}/valid.dart')
          .writeAsString('void main() {}\n');
      await File('${directory.path}/broken.dart').writeAsString('void main(\n');

      final status = await tasks.format();

      expect(status, isNot(0), reason: '$output$errors');
      expect(
        output.toString(),
        allOf(contains('> dart format .'), contains('Formatted 1 file')),
      );
      expect(output.toString(), isNot(contains('broken.dart')));
      expect(
        errors.toString(),
        allOf(contains('broken.dart'), contains('Expected')),
      );
    },
  );
}
