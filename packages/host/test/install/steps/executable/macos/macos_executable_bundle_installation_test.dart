import 'dart:io';

import 'package:rudra_host/src/install/steps/executable/host_executable_bundle.dart';
import 'package:rudra_host/src/install/steps/executable/macos/macos_executable_bundle_install_step.dart';
import 'package:rudra_host/src/install/steps/executable/macos/macos_executable_bundle_provisioner.dart';
import 'package:rudra_host/src/storage/macos/macos_storage_validation.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

/// Verifies executable bundle provisioning through the portable installer.
///
/// Tests exercise actual macOS filesystem resources under the
/// current process identity.
///
/// No test accesses production directories, changes operating-system
/// groups or executes the supplied bundle artifacts.
void main() {
  late Directory directory;
  late Directory source_directory;
  late HostExecutableBundle source;
  late MacOsStorageValidation validation;
  late MacOsExecutableBundleProvisioner provisioner;
  late HostInstaller installer;

  late File executable;
  late File library;
  late File asset;

  late int uid;
  late int gid;

  group('macOS executable bundle installation', () {
    setUp(() async {
      final fixture = await Directory.systemTemp.createTemp(
        'rudra-executable-installation-',
      );

      directory = Directory(await fixture.resolveSymbolicLinks());

      final native = DarwinLStat().inspect(directory.path);

      uid = native.uid;
      gid = native.gid;

      source_directory = Directory('${directory.path}/source');

      executable = File('${source_directory.path}/Contents/MacOS/rudra');

      library = File('${source_directory.path}/Contents/lib/libsqlite3.dylib');

      asset = File('${source_directory.path}/assets/nested/data.bin');

      await executable.create(recursive: true);
      await library.create(recursive: true);
      await File('${source_directory.path}/Contents/Info.plist')
          .writeAsString(MacOsResourceLayout.info_plist);
      final agent = await File(
        '${source_directory.path}/${MacOsResourceLayout.login_agent_path}',
      ).create(recursive: true);
      await agent.writeAsString(MacOsResourceLayout.login_agent_plist);
      await asset.create(recursive: true);

      await executable.writeAsBytes([1, 2, 3, 4]);
      await library.writeAsBytes([5, 6, 7, 8]);
      await asset.writeAsBytes([9, 10, 11, 12]);

      // Establish deterministic source permissions independently
      // of the current process umask.
      await _chmod('0755', source_directory.path);

      for (final entry in source_directory.listSync(
        recursive: true,
        followLinks: false,
      )) {
        await _chmod(entry is Directory ? '0755' : '0644', entry.path);
      }

      await _chmod('0755', executable.path);

      source = HostExecutableBundle(directory: source_directory);

      validation = MacOsStorageValidation(
        data_directory: '${directory.path}/Rudra',
        administrator_uid: uid,
      );

      provisioner = MacOsExecutableBundleProvisioner(
        validation: validation,
        administrator_gid: gid,
      );

      installer = HostInstaller(
        steps: [
          MacOsExecutableBundleInstallStep(
            source: source,
            provisioner: provisioner,
          ),
        ],
      );
    });

    tearDown(() async {
      await directory.delete(recursive: true);
    });

    test('construction and planning do not create resources', () async {
      final plan = await installer.plan();

      expect(plan.can_execute, isTrue);
      expect(plan.is_satisfied, isFalse);

      expect(Directory(provisioner.bundle_directory).existsSync(), isFalse);

      expect(Directory(validation.data_directory).existsSync(), isFalse);
    });

    test('executable installation has no storage prerequisites', () {
      final step = MacOsExecutableBundleInstallStep(
        source: source,
        provisioner: provisioner,
      );

      expect(step.id, 'executable.bundle');
      expect(step.prerequisites, isEmpty);
    });

    test('installs the complete bundle without creating storage', () async {
      final result = await installer.install();

      expect(
        result.is_successful,
        isTrue,
        reason: result.entries
            .map((entry) => '${entry.description}: ${entry.error}')
            .join('\n'),
      );

      expect(result.entries.single.status, HostInstallStepStatus.applied);

      expect(
        File(provisioner.executable_path).readAsBytesSync(),
        executable.readAsBytesSync(),
      );

      expect(
        File('${provisioner.bundle_directory}/Contents/lib/libsqlite3.dylib')
            .readAsBytesSync(),
        library.readAsBytesSync(),
      );

      expect(
        File('${provisioner.bundle_directory}/assets/nested/data.bin')
            .readAsBytesSync(),
        asset.readAsBytesSync(),
      );

      expect(Directory(validation.data_directory).existsSync(), isFalse);

      expect((await installer.verify()).is_satisfied, isTrue);
    });

    test('establishes exact installed ownership and permissions', () async {
      expect((await installer.install()).is_successful, isTrue);

      final native = DarwinLStat();

      final installed = Directory(provisioner.bundle_directory);

      final entries = [
        installed,
        ...installed.listSync(recursive: true, followLinks: false),
      ];

      for (final entry in entries) {
        final security = native.inspect_security(entry.path);
        final metadata = security.metadata;

        expect(security.has_extended_acl, isFalse);
        expect(metadata.uid, uid);
        expect(metadata.gid, gid);

        final is_executable = entry.path == provisioner.executable_path;

        expect(
          metadata.permissions,
          entry is Directory || is_executable
              ? MacOsExecutableBundleProvisioner.executable_permissions
              : MacOsExecutableBundleProvisioner.file_permissions,
        );

        if (entry is File) {
          expect(metadata.links, 1);
        }
      }
    });

    test('successful publication removes private staging resources', () async {
      expect((await installer.install()).is_successful, isTrue);

      expect(
        directory.listSync().where(
          (entry) => entry.path.contains('.rudra-bundle-install-'),
        ),
        isEmpty,
      );
    });

    test('repeated installation preserves installed identities', () async {
      expect((await installer.install()).is_successful, isTrue);

      final native = DarwinLStat();

      final original_directory = native.inspect(provisioner.bundle_directory);

      final original_executable = native.inspect(provisioner.executable_path);

      final repeated = await installer.install();

      expect(repeated.is_successful, isTrue);

      expect(repeated.entries.single.status, HostInstallStepStatus.unchanged);

      expect(
        native.inspect(provisioner.bundle_directory).inode,
        original_directory.inode,
      );

      expect(
        native.inspect(provisioner.executable_path).inode,
        original_executable.inode,
      );
    });

    test('different source bytes require explicit upgrade', () async {
      expect((await installer.install()).is_successful, isTrue);

      final installed = File(provisioner.executable_path);

      final original = installed.readAsBytesSync();

      // Keep the length unchanged to verify that comparison
      // checks actual contents rather than only file size.
      await executable.writeAsBytes([4, 3, 2, 1]);

      final plan = await installer.plan();

      expect(plan.can_execute, isFalse);

      final result = await installer.install();

      expect(result.is_successful, isFalse);
      expect(installed.readAsBytesSync(), original);
    });

    test('additional source resources require explicit upgrade', () async {
      expect((await installer.install()).is_successful, isTrue);

      final additional = File('${source_directory.path}/assets/additional.bin');

      await additional.writeAsBytes([13, 14]);
      await _chmod('0644', additional.path);

      expect((await installer.plan()).can_execute, isFalse);

      expect(
        File('${provisioner.bundle_directory}/assets/additional.bin')
            .existsSync(),
        isFalse,
      );
    });

    test('rejects a missing source executable', () async {
      await executable.delete();

      final result = await installer.install();

      expect(result.is_successful, isFalse);

      expect(Directory(provisioner.bundle_directory).existsSync(), isFalse);
    });

    test('rejects a non-executable source entrypoint', () async {
      await _chmod('0644', executable.path);

      expect((await installer.plan()).can_execute, isFalse);
    });

    test('rejects a missing SQLite native library', () async {
      await library.delete();

      final result = await installer.install();

      expect(result.is_successful, isFalse);

      expect(Directory(provisioner.bundle_directory).existsSync(), isFalse);
    });

    test('rejects a missing source bundle', () async {
      await source_directory.delete(recursive: true);

      expect((await installer.plan()).can_execute, isFalse);
    });

    test('rejects symbolic source files without following targets', () async {
      final evidence = File('${directory.path}/evidence');

      await evidence.writeAsString('retain this');

      await library.delete();

      await Link(library.path).create(evidence.path);

      final result = await installer.install();

      expect(result.is_successful, isFalse);
      expect(await evidence.readAsString(), 'retain this');

      expect(Directory(provisioner.bundle_directory).existsSync(), isFalse);
    });

    test('rejects multiply linked source files', () async {
      final link = '${source_directory.path}/Contents/lib/linked.dylib';

      final result = await Process.run('/bin/ln', [library.path, link]);

      expect(result.exitCode, 0);

      expect((await installer.plan()).can_execute, isFalse);

      expect(DarwinLStat().inspect(library.path).links, 2);
    });

    test('rejects group-writable source resources', () async {
      await _chmod('0664', library.path);

      expect((await installer.plan()).can_execute, isFalse);

      expect(DarwinLStat().inspect(library.path).permissions, 0x01B4);
    });

    test('rejects source resources with extended ACLs', () async {
      final result = await Process.run('/bin/chmod', [
        '+a',
        'everyone allow read',
        library.path,
      ]);

      expect(result.exitCode, 0);

      expect((await installer.plan()).can_execute, isFalse);
    });

    test('rejects unsafe installed executable permissions', () async {
      expect((await installer.install()).is_successful, isTrue);

      await _chmod('0775', provisioner.executable_path);

      final result = await installer.install();

      expect(result.is_successful, isFalse);

      expect(
        DarwinLStat().inspect(provisioner.executable_path).permissions,
        0x01FD,
      );
    });

    test('rejects incomplete installed bundles without repair', () async {
      expect((await installer.install()).is_successful, isTrue);

      final installed_library = File(
        '${provisioner.bundle_directory}/Contents/lib/libsqlite3.dylib',
      );

      await installed_library.delete();

      final result = await installer.install();

      expect(result.is_successful, isFalse);
      expect(installed_library.existsSync(), isFalse);

      expect(File(provisioner.executable_path).existsSync(), isTrue);
    });

    test('rejects symbolic installed bundle directories', () async {
      final unrelated = Directory('${directory.path}/unrelated');

      await unrelated.create();

      final evidence = File('${unrelated.path}/evidence');

      await evidence.writeAsString('unchanged');

      await Link(provisioner.bundle_directory).create(unrelated.path);

      final result = await installer.install();

      expect(result.is_successful, isFalse);
      expect(await evidence.readAsString(), 'unchanged');
    });

    test('rejects multiply linked installed executable files', () async {
      expect((await installer.install()).is_successful, isTrue);

      final result = await Process.run('/bin/ln', [
        provisioner.executable_path,
        '${directory.path}/external-link',
      ]);

      expect(result.exitCode, 0);

      expect((await installer.plan()).can_execute, isFalse);

      expect(DarwinLStat().inspect(provisioner.executable_path).links, 2);
    });

    test(
      'source-free installation cannot establish missing artifacts',
      () async {
        final source_free = HostInstaller(
          steps: [MacOsExecutableBundleInstallStep(provisioner: provisioner)],
        );

        expect((await source_free.plan()).can_execute, isFalse);

        expect(Directory(provisioner.bundle_directory).existsSync(), isFalse);
      },
    );

    test('source-free verification validates installed structure', () async {
      expect((await installer.install()).is_successful, isTrue);

      await source_directory.delete(recursive: true);

      final source_free = HostInstaller(
        steps: [MacOsExecutableBundleInstallStep(provisioner: provisioner)],
      );

      expect((await source_free.verify()).is_satisfied, isTrue);
    });

    test('copy failure removes private staging without publishing', () async {
      // An ordinary non-root process cannot read this file.
      // Initial structural inspection can still observe it.
      await _chmod('0000', library.path);

      try {
        final result = await installer.install();

        expect(result.is_successful, isFalse);

        expect(Directory(provisioner.bundle_directory).existsSync(), isFalse);

        expect(
          directory.listSync().where(
            (entry) => entry.path.contains('.rudra-bundle-install-'),
          ),
          isEmpty,
        );
      } finally {
        await _chmod('0644', library.path);
      }
    }, skip: !Platform.isMacOS || macos_effective_uid() == 0);

    test('uninstallation retains the shared executable bundle', () async {
      expect((await installer.install()).is_successful, isTrue);

      final installed = File(provisioner.executable_path);

      final original = installed.readAsBytesSync();

      await source_directory.delete(recursive: true);

      final result = await installer.uninstall();

      expect(result.is_successful, isTrue);

      expect(result.entries.single.status, HostInstallStepStatus.unchanged);

      expect(installed.readAsBytesSync(), original);
    });

    test('installation leaves existing workflow data untouched', () async {
      final data = Directory(validation.data_directory);

      await data.create();

      final database = File('${data.path}/rudra.sqlite');

      await database.writeAsString('retained workflow data');

      expect((await installer.install()).is_successful, isTrue);

      expect(await database.readAsString(), 'retained workflow data');

      expect((await installer.uninstall()).is_successful, isTrue);

      expect(await database.readAsString(), 'retained workflow data');
    });

    test('rejects unsafe destination ancestors without repair', () async {
      await _chmod('0777', directory.path);

      try {
        expect((await installer.plan()).can_execute, isFalse);

        expect(Directory(provisioner.bundle_directory).existsSync(), isFalse);
      } finally {
        await _chmod('0700', directory.path);
      }
    });
  }, skip: !Platform.isMacOS);
}

/// Assigns native [mode] to the isolated resource at [path].
///
/// Fails the test if the native permission operation fails.
Future<void> _chmod(String mode, String path) async {
  final result = await Process.run('/bin/chmod', [mode, path]);

  expect(result.exitCode, 0, reason: result.stderr.toString());
}
