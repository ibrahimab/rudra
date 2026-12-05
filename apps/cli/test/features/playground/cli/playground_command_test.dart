import 'dart:io';
import 'dart:isolate';

import 'package:rudra_cli/rudra_cli.dart';
import 'package:rudra_cli/src/features/playground/cli/playground_cli_module.dart';
import 'package:test/test.dart';

/// Exercises development subcommand routing and standalone traversal output.
void main() {
  test('renders the SDK scope and traversal experiment without ANSI on a plain sink', () async {
    final library = await Isolate.resolvePackageUri(
      Uri.parse('package:rudra_cli/rudra_cli.dart'),
    );
    final repo = File.fromUri(library!).parent.parent.parent.parent;
    final output = StringBuffer();

    final status = await IOOverrides.runZoned(
      () => (RudraCli(
        profile: CliBuildProfile.development,
      )..register_module(PlaygroundCliModule(output))).run(['playground']),
      getCurrentDirectory: () => repo,
    );

    expect(status, RudraExitCode.success.value);
    final report = output.toString();
    expect(report, contains('REQUESTED SCOPE'));
    expect(report, contains('EFFECTIVE SCOPE'));
    expect(report, contains('TRAVERSAL RESULT'));
    expect(report, contains('[+] lib'));
    expect(report, contains('[-] scope_builder.dart'));
    expect(report, contains('Declarations'));
    expect(report, isNot(contains('\x1b')));
  }, skip: !Platform.isMacOS);
}
