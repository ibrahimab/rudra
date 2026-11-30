import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:test/test.dart';

/// Exercises the extended stat ABI and permission changes on real descriptors.
void main() {
  group('Darwin descriptor security', () {
    late Directory directory;
    late DarwinLStat stat;
    late DarwinFlock native;
    late String path;

    setUp(() {
      directory = Directory('/private/tmp').createTempSync('rudra-fstat-');
      addTearDown(() => directory.deleteSync(recursive: true));
      path = '${directory.path}/lock';
      stat = DarwinLStat();
      native = DarwinFlock();
    });

    test('reports native identity, permissions, hard links and ACLs', () async {
      final descriptor = native.try_acquire(
        path,
        mode: DarwinLockMode.exclusive,
        file_policy: DarwinLockFilePolicy.create_new,
      )!;
      addTearDown(() => native.release(descriptor: descriptor, path: path));

      final pathname = stat.inspect_security(path);
      final opened = stat.inspect_descriptor_security(descriptor, path: path);
      expect(opened.metadata.is_same_entry(pathname.metadata), isTrue);
      expect(opened.metadata.uid, macos_effective_uid());
      expect(opened.metadata.gid, pathname.metadata.gid);
      expect(opened.metadata.type, DarwinFileType.regular_file);
      expect(opened.metadata.permissions, DarwinMode.owner_read_write);
      expect(opened.metadata.links, 1);
      expect(opened.has_extended_acl, isFalse);

      final hard_link = await Process.run('/bin/ln', [path, '$path.link']);
      expect(hard_link.exitCode, 0, reason: '${hard_link.stderr}');
      final acl = await Process.run('/bin/chmod', [
        '+a',
        'everyone allow read',
        path,
      ]);
      expect(acl.exitCode, 0, reason: '${acl.stderr}');

      final changed = stat.inspect_descriptor_security(descriptor, path: path);
      expect(changed.metadata.is_same_entry(opened.metadata), isTrue);
      expect(changed.metadata.links, 2);
      expect(changed.has_extended_acl, isTrue);
    });

    test('reconfigures only the opened entry after pathname replacement', () {
      final descriptor = native.try_acquire(
        path,
        mode: DarwinLockMode.exclusive,
        file_policy: DarwinLockFilePolicy.create_new,
      )!;
      addTearDown(() => native.release(descriptor: descriptor, path: path));

      final retained = File(path).renameSync('$path.retained');
      final replacement = native.try_acquire(
        path,
        mode: DarwinLockMode.exclusive,
        file_policy: DarwinLockFilePolicy.create_new,
      )!;
      addTearDown(() => native.release(descriptor: replacement, path: path));
      final replacement_before = stat.inspect(path);

      const mode = DarwinMode.owner_read_write | DarwinMode.other_read;
      native.set_permissions(
        descriptor: descriptor,
        path: path,
        permissions: mode,
      );

      final opened = stat.inspect_descriptor_security(descriptor, path: path);
      expect(
        opened.metadata.is_same_entry(stat.inspect(retained.path)),
        isTrue,
      );
      expect(opened.metadata.is_same_entry(replacement_before), isFalse);
      expect(opened.metadata.permissions, mode);
      expect(stat.inspect(path).permissions, replacement_before.permissions);
    });

    test('retains the fstatx_np operation and EBADF for an invalid fd', () {
      expect(
        () => stat.inspect_descriptor_security(-1, path: path),
        throwsA(
          isA<FileSystemException>()
              .having((error) => error.path, 'path', path)
              .having(
                (error) => error.osError?.message,
                'operation',
                'fstatx_np',
              )
              .having((error) => error.osError?.errorCode, 'EBADF', 9),
        ),
      );
    });
  }, skip: !Platform.isMacOS);
}
