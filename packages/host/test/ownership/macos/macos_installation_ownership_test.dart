import 'dart:convert';
import 'dart:io';

import 'package:rudra_host/src/ownership/macos/macos_installation_ownership.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:test/test.dart';

/// Verifies native installation coordination against isolated resources.
///
/// No test requires administrator privileges or accesses production
/// installation paths. Independent process tests exercise actual
/// Darwin kernel locking semantics.
void main() {
  const process_timeout = Duration(seconds: 30);

  late Directory directory;
  late String lock_path;
  late MacOsInstallationOwnership ownership;

  group('MacOsInstallationOwnership', () {
    setUp(() async {
      final fixture = await Directory.systemTemp.createTemp(
        'rudra-installation-ownership-',
      );

      directory = Directory(await fixture.resolveSymbolicLinks());
      lock_path = '${directory.path}/installation.lock';

      ownership = MacOsInstallationOwnership(
        lock_path: lock_path,
        administrator_uid: macos_effective_uid(),
      );
    });

    tearDown(() async {
      await directory.delete(recursive: true);
    });

    test('construction does not establish resources', () async {
      expect(await File(lock_path).exists(), isFalse);
    });

    test('host acquisition never creates missing resources', () async {
      await expectLater(
        ownership.acquire_host(),
        throwsA(isA<FileSystemException>()),
      );

      expect(await File(lock_path).exists(), isFalse);
    });

    test('installer establishes and retains the lock file', () async {
      final lease = await ownership.acquire_installer();

      try {
        final security = DarwinLStat().inspect_security(lock_path);

        expect(lease.mode, DarwinLockMode.exclusive);
        expect(security.has_extended_acl, isFalse);
        expect(security.metadata.uid, macos_effective_uid());
        expect(security.metadata.permissions, 0x01A4);
        expect(security.metadata.links, 1);
        expect(security.metadata.type, DarwinFileType.regular_file);
      } finally {
        await lease.release();
      }

      expect(await File(lock_path).exists(), isTrue);
    });

    test('repeated installation retains the existing inode', () async {
      final first = await ownership.acquire_installer();
      final previous = DarwinLStat().inspect(lock_path);

      await first.release();

      final second = await ownership.acquire_installer();

      try {
        final current = DarwinLStat().inspect(lock_path);

        expect(current.inode, previous.inode);
        expect(current.device_id, previous.device_id);
      } finally {
        await second.release();
      }
    });

    test('rejects installation by an unexpected effective user', () async {
      final unauthorized = MacOsInstallationOwnership(
        lock_path: lock_path,
        administrator_uid: macos_effective_uid() + 1,
      );

      await expectLater(
        unauthorized.acquire_installer(),
        throwsA(isA<FileSystemException>()),
      );

      expect(await File(lock_path).exists(), isFalse);
    });

    test('multiple shared leases exclude installation', () async {
      final initial = await ownership.acquire_installer();
      await initial.release();

      final first = await ownership.acquire_host();

      try {
        final second = await ownership.acquire_host();

        try {
          await expectLater(
            ownership.acquire_installer(),
            throwsA(isA<MacOsInstallationBusyException>()),
          );
        } finally {
          await second.release();
        }
      } finally {
        await first.release();
      }

      final installer = await ownership.acquire_installer();
      await installer.release();
    });

    test('exclusive ownership rejects hosts and installers', () async {
      final installer = await ownership.acquire_installer();

      try {
        await expectLater(
          ownership.acquire_host(),
          throwsA(isA<MacOsInstallationBusyException>()),
        );

        await expectLater(
          ownership.acquire_installer(),
          throwsA(isA<MacOsInstallationBusyException>()),
        );
      } finally {
        await installer.release();
      }
    });

    test('repeated release cannot close a subsequent lease', () async {
      final first = await ownership.acquire_installer();
      await first.release();

      final second = await ownership.acquire_installer();

      try {
        await first.release();

        await expectLater(
          ownership.acquire_installer(),
          throwsA(isA<MacOsInstallationBusyException>()),
        );
      } finally {
        await second.release();
      }
    });

    test('rejects a symbolic lock without changing its target', () async {
      final target = File('${directory.path}/unrelated');
      await target.writeAsString('unchanged');

      await Link(lock_path).create(target.path);

      await expectLater(
        ownership.acquire_installer(),
        throwsA(isA<FileSystemException>()),
      );

      expect(await target.readAsString(), 'unchanged');
    });

    test('rejects existing unsafe permissions without repair', () async {
      final initial = await ownership.acquire_installer();
      await initial.release();

      await _chmod('0666', lock_path);

      await expectLater(
        ownership.acquire_installer(),
        throwsA(isA<FileSystemException>()),
      );

      await expectLater(
        ownership.acquire_host(),
        throwsA(isA<FileSystemException>()),
      );

      expect(DarwinLStat().inspect(lock_path).permissions, 0x01B6);
    });

    test('rejects a multiply linked coordination resource', () async {
      final initial = await ownership.acquire_installer();
      await initial.release();

      final result = await Process.run('/bin/ln', [
        lock_path,
        '${directory.path}/second-link',
      ]);

      expect(result.exitCode, 0, reason: result.stderr.toString());

      await expectLater(
        ownership.acquire_installer(),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('rejects a writable coordination parent', () async {
      await _chmod('0777', directory.path);

      try {
        await expectLater(
          ownership.acquire_installer(),
          throwsA(isA<FileSystemException>()),
        );

        expect(await File(lock_path).exists(), isFalse);
      } finally {
        await _chmod('0700', directory.path);
      }
    });

    for (final mode in DarwinLockMode.values) {
      test('independent ${mode.name} holder coordinates acquisition', () async {
        final initial = await ownership.acquire_installer();
        await initial.release();

        final fixture = File(
          'test/ownership/macos/fixtures/hold_installation.dart',
        ).absolute;

        final process = await Process.start(Platform.resolvedExecutable, [
          fixture.path,
          lock_path,
          mode.name,
        ]);

        final diagnostics = process.stderr.transform(utf8.decoder).join();

        final completion = process.exitCode;

        try {
          final readiness = await process.stdout
              .transform(utf8.decoder)
              .transform(const LineSplitter())
              .first
              .timeout(process_timeout);

          expect(readiness, 'ready');

          await expectLater(
            ownership.acquire_installer(),
            throwsA(isA<MacOsInstallationBusyException>()),
          );

          if (mode == DarwinLockMode.shared) {
            final additional = await ownership.acquire_host();
            await additional.release();
          } else {
            await expectLater(
              ownership.acquire_host(),
              throwsA(isA<MacOsInstallationBusyException>()),
            );
          }

          // Termination must release kernel ownership without
          // requiring removal of the persistent lock file.
          expect(process.kill(ProcessSignal.sigkill), isTrue);
          expect(await completion.timeout(process_timeout), isNot(0));
          expect(await diagnostics, isEmpty);

          final replacement = await ownership.acquire_installer();
          await replacement.release();

          expect(await File(lock_path).exists(), isTrue);
        } finally {
          process.kill(ProcessSignal.sigkill);
          await completion.timeout(process_timeout);
          final errors = await diagnostics;
          if (errors.isNotEmpty) printOnFailure(errors);
        }
      });
    }
  }, skip: !Platform.isMacOS);
}

/// Assigns [mode] to an isolated test resource at [path].
///
/// Fails the test when the native permission operation fails.
Future<void> _chmod(String mode, String path) async {
  final result = await Process.run('/bin/chmod', [mode, path]);

  expect(result.exitCode, 0, reason: result.stderr.toString());
}
