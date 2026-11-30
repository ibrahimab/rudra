import 'dart:io';

import 'package:rudra_host/src/ownership/macos/macos_host_ownership_provider.dart';
import 'package:rudra_host/src/plugins/service/macos/ownership/macos_host_execution_probe.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:test/test.dart';

/// Verifies non-retaining native host execution probes.
void main() {
  late Directory directory;
  late MacOsHostExecutionProbe probe;
  late MacOsHostOwnershipProvider provider;

  group('MacOsHostExecutionProbe', () {
    setUp(() async {
      final temporary = await Directory.systemTemp.createTemp(
        'rudra-service-probe-',
      );

      directory = Directory(await temporary.resolveSymbolicLinks());

      final result = await Process.run('/bin/chmod', ['0700', directory.path]);

      expect(result.exitCode, 0);

      probe = MacOsHostExecutionProbe(
        uid: macos_effective_uid(),
        runtime_directory: directory.path,
      );

      provider = MacOsHostOwnershipProvider(runtime_directory: directory.path);
    });

    tearDown(() async {
      await directory.delete(recursive: true);
    });

    test('does not create an absent host execution lock', () async {
      expect(await probe.is_owned(), isFalse);

      expect(
        File('${directory.path}/${MacOsResourceLayout.lock_name}').existsSync(),
        isFalse,
      );
    });

    test('observes competing native host execution ownership', () async {
      final lease = await provider.acquire();

      try {
        expect(await probe.is_owned(), isTrue);
      } finally {
        await lease.release();
      }
    });

    test('temporary ownership is released before returning', () async {
      final first = await provider.acquire();
      await first.release();

      expect(await probe.is_owned(), isFalse);

      final second = await provider.acquire();
      await second.release();
    });

    test('rejects an incompatible host execution resource', () async {
      final path = '${directory.path}/${MacOsResourceLayout.lock_name}';

      final target = File('${directory.path}/unrelated')
        ..writeAsStringSync('unchanged');

      Link(path).createSync(target.path);

      await expectLater(probe.is_owned(), throwsA(isA<FileSystemException>()));

      expect(target.readAsStringSync(), 'unchanged');
    });
  }, skip: !Platform.isMacOS);
}
