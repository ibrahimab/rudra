import 'dart:io';

import 'package:rudra_host/src/lifecycle/macos/macos_managed_host.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:test/test.dart';

void main() {
  test('launches the installed application through Launch Services', () async {
    final calls = <(String, List<String>)>[];

    await MacOsManagedHost(501).launch(
      run: (executable, arguments) async {
        calls.add((executable, arguments));
        return ProcessResult(0, 0, '', '');
      },
    );

    final (executable, arguments) = calls.single;
    expect(executable, '/usr/bin/open');
    expect(arguments, [
      '-n',
      '-g',
      '-j',
      '-a',
      MacOsResourceLayout.bundle_directory,
      '--args',
      '_host-run',
    ]);
  });

  test('surfaces Launch Services failure with the native diagnostic', () async {
    await expectLater(
      MacOsManagedHost(501).launch(
        run: (_, _) async => ProcessResult(0, 1, '', 'Cannot open bundle.\n'),
      ),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          'Launch Services could not start Rudra (exit 1). Cannot open bundle.',
        ),
      ),
    );
  });
}
