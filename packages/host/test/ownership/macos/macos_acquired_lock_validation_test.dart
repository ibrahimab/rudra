import 'dart:io';

import 'package:rudra_host/src/ownership/macos/macos_host_ownership_lease.dart';
import 'package:rudra_host/src/ownership/ownership_rollback.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:test/test.dart';

/// Validates real lock descriptors against deliberately changed pathnames.
void main() {
  group('Acquired macOS lock validation', () {
    late Directory directory;
    late String path;
    late DarwinFlock native;
    late int uid;

    setUp(() {
      directory = Directory('/private/tmp').createTempSync('rudra-lock-check-');
      addTearDown(() => directory.deleteSync(recursive: true));
      path = '${directory.path}/rudra.lock';
      native = DarwinFlock();
      uid = macos_effective_uid();
    });

    /// Creates and locks a fresh entry at [location].
    int create_lock(String location) => native.try_acquire(
      location,
      mode: DarwinLockMode.exclusive,
      file_policy: DarwinLockFilePolicy.create_new,
    )!;

    test(
      'rejects a different descriptor between matching pathname reads',
      () async {
        native.release(descriptor: create_lock(path), path: path);
        final original = MacOsRuntimeValidation.inspect_lock(
          path: path,
          uid: uid,
        )!;
        final saved = File(path).renameSync('$path.original');
        final replacement = create_lock(path);
        final displaced = File(path).renameSync('$path.displaced');
        saved.renameSync(path);
        final restored = MacOsRuntimeValidation.inspect_lock(
          path: path,
          uid: uid,
        )!;
        expect(restored.is_same_entry(original), isTrue);

        final lease = MacOsHostOwnershipLease(
          native: native,
          descriptor: replacement,
          path: path,
        );
        addTearDown(lease.release);

        await expectLater(
          run_with_ownership_rollback(
            lease,
            () => MacOsRuntimeValidation.require_acquired_lock(
              path: path,
              uid: uid,
              descriptor: replacement,
              previous: original,
            ),
          ),
          throwsA(
            isA<FileSystemException>().having(
              (error) => error.message,
              'diagnostic',
              contains('descriptor does not match'),
            ),
          ),
        );

        // Rollback released the displaced entry while preserving both files.
        final other = native.try_acquire(
          displaced.path,
          mode: DarwinLockMode.exclusive,
        );
        expect(other, isNotNull);
        native.release(descriptor: other!, path: displaced.path);
        expect(File(path).existsSync(), isTrue);
        expect(displaced.existsSync(), isTrue);
      },
    );

    test(
      'new ownership requires a matching descriptor without prior metadata',
      () {
        final created = create_lock(path);
        addTearDown(() => native.release(descriptor: created, path: path));

        void validate() => MacOsRuntimeValidation.require_acquired_lock(
          path: path,
          uid: uid,
          descriptor: created,
          previous: null,
        );
        expect(validate, returnsNormally);

        File(path).renameSync('$path.displaced');
        native.release(descriptor: create_lock(path), path: path);
        expect(validate, throwsA(isA<FileSystemException>()));
      },
    );

    test(
      'validates the opened ACL even when the pathname is healthy',
      () async {
        final descriptor = create_lock(path);
        addTearDown(() => native.release(descriptor: descriptor, path: path));
        final moved = File(path).renameSync('$path.displaced');
        native.release(descriptor: create_lock(path), path: path);
        final acl = await Process.run('/bin/chmod', [
          '+a',
          'everyone allow read',
          moved.path,
        ]);
        expect(acl.exitCode, 0, reason: '${acl.stderr}');

        expect(
          () => MacOsRuntimeValidation.require_acquired_lock(
            path: path,
            uid: uid,
            descriptor: descriptor,
            previous: null,
          ),
          throwsA(
            isA<FileSystemException>().having(
              (error) => error.message,
              'diagnostic',
              contains('Invalid opened'),
            ),
          ),
        );
      },
    );
  }, skip: !Platform.isMacOS);
}
