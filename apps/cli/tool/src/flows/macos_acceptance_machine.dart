import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
// Trusted development tooling reuses the production native validators.
import 'package:rudra_host/src/ownership/macos/macos_installation_ownership.dart';
import 'package:rudra_host/src/storage/macos/macos_authorized_group.dart';
import 'package:rudra_host/src/storage/macos/macos_storage_validation.dart';
import 'package:rudra_persistence_sqlite/rudra_persistence_sqlite.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';

import 'flow_processes.dart';
import 'flow_report.dart';

/// Identity and contents of a known managed entry, without following links.
typedef ResourceEvidence = ({
  int device,
  int inode,
  int mode,
  int uid,
  int gid,
  String? digest,
});

/// Read-only observations used around native operations.
final class InstallationEvidence {
  const InstallationEvidence(this.group, this.member, this.paths);

  final DarwinGroupIdentity? group;
  final bool member;
  final Map<String, ResourceEvidence?> paths;

  bool get fresh =>
      group == null && paths.values.every((entry) => entry == null);

  bool same_as(InstallationEvidence other, {Set<String> except = const {}}) =>
      group == other.group &&
      member == other.member &&
      paths.entries.every(
        (entry) =>
            except.contains(entry.key) || entry.value == other.paths[entry.key],
      );
}

/// Native observations for the concrete macOS installation acceptance flow.
class MacOsAcceptanceMachine {
  MacOsAcceptanceMachine(this._start);

  final StartFlowChild _start;
  static const _storage = MacOsStorageValidation();
  static const _ownership = MacOsInstallationOwnership();
  static const sqlite_library = 'lib/libsqlite3.dylib';
  static const installed = MacOsResourceLayout.executable_path;
  static const installed_library =
      '${MacOsResourceLayout.bundle_directory}/$sqlite_library';

  late DarwinUserIdentity _user;
  String get username => _user.name;
  int get uid => _user.uid;

  String get runtime => MacOsResourceLayout.user_runtime(uid);
  String get lock => '$runtime/${MacOsResourceLayout.lock_name}';
  String get endpoint => '$runtime/${MacOsResourceLayout.socket_name}';
  Set<String> get private_paths => {runtime, lock, endpoint};

  /// Checks system tools, native identity, trusted destinations and ownership.
  Future<void> preflight(FlowStage stage, {required bool authorized}) async {
    if (!Platform.isMacOS) throw const FlowBlocked('This flow requires macOS.');
    final effective_uid = macos_effective_uid();
    if (effective_uid <= 0) {
      throw const FlowBlocked(
        'Run the development CLI as the intended non-root user.',
      );
    }

    final required_tools = [
      '/usr/bin/id',
      '/usr/bin/dscl',
      '/usr/bin/dscacheutil',
      '/usr/sbin/dseditgroup',
      '/bin/mkdir',
      '/bin/rmdir',
      '/bin/ln',
      '/usr/bin/chgrp',
      '/usr/bin/cmp',
      '/bin/chmod',
      '/usr/sbin/chown',
      '/usr/bin/pgrep',
      '/usr/sbin/lsof',
      if (authorized) '/usr/bin/sudo',
    ];
    for (final executable in required_tools) {
      if (!File(executable).existsSync()) {
        throw FlowBlocked(
          'Required system tool is unavailable at $executable.',
        );
      }
    }
    stage.check('Required system tools are present.', true);

    final login = await run_flow_process(
      _start,
      const FlowInvocation('/usr/bin/id', ['-un']),
      stage,
    );
    if (login.exitCode != 0) {
      throw const FlowBlocked('Unable to resolve the effective user name.');
    }

    final services = _services(stage);
    _user = await services.resolve_user((login.stdout as String).trim());
    if (_user.uid != effective_uid) {
      throw const FlowBlocked(
        'Directory Services identity differs from the effective UID.',
      );
    }
    stage.check(
      'Effective identity is ${_user.name} (UID ${_user.uid}).',
      true,
    );
    await _storage.validate_ancestor_boundary();
    final coordinated = await _ownership.is_provisioned();
    stage.check(
      'Production destination and coordination parents are protected.',
      true,
    );

    final running = await run_flow_process(
      _start,
      const FlowInvocation('/usr/bin/pgrep', [
        '-f',
        r'(^|[ /])(rudra|rudra[.]dart|rudra_dev[.]dart)[[:space:]]+host[[:space:]]+start([[:space:]]|$)',
      ]),
      stage,
      expected: 1,
    );
    if (running.exitCode != 1) {
      if (running.exitCode == 0) {
        throw const FlowBlocked(
          'A potentially incompatible Rudra host is running.',
        );
      }
      throw const FlowBlocked(
        'The operating system process list could not be inspected.',
      );
    }

    if (resource(endpoint) != null ||
        (coordinated &&
            !lock_available(MacOsResourceLayout.installation_lock))) {
      throw const FlowBlocked(
        'A native endpoint already exists or installation ownership is held.',
      );
    }
    final native_lock = MacOsRuntimeValidation.inspect_lock(
      path: lock,
      uid: uid,
    );
    if (native_lock != null && !lock_available(lock)) {
      throw const FlowBlocked(
        'The intended user already has a host ownership lease.',
      );
    }
    stage.check(
      'No existing endpoint or incompatible ownership was observed.',
      true,
    );
  }

  /// Inspects the two required files in the actual compiled bundle.
  void check_bundle(FlowStage stage, String bundle) {
    final executable = _entry(
      '$bundle/${MacOsResourceLayout.executable_relative_path}',
    );
    final library = _entry('$bundle/$sqlite_library');
    stage.check(
      'The bundle contains a nonempty executable at bin/rudra.',
      executable?.type == DarwinFileType.regular_file &&
          executable!.logical_size_bytes > 0 &&
          (executable.permissions & DarwinMode.owner_execute) != 0,
    );
    stage.check(
      'The bundle contains a nonempty SQLite dylib at $sqlite_library.',
      library?.type == DarwinFileType.regular_file &&
          library!.logical_size_bytes > 0,
    );
  }

  /// Captures the exact managed paths, including retained SQLite file bytes.
  Future<InstallationEvidence> observe(
    FlowStage stage, {
    bool hash_files = true,
  }) async {
    final services = _services(stage);
    final group = await MacOsAuthorizedGroup.resolve(services);
    final member =
        group != null &&
        (await services.group_ids(username)).contains(group.gid);
    const data = MacOsResourceLayout.data_directory;
    const database = MacOsResourceLayout.database_path;
    const bundle = MacOsResourceLayout.bundle_directory;
    final paths = <String, ResourceEvidence?>{
      for (final path in [
        data,
        MacOsResourceLayout.runtime_directory,
        ...private_paths,
        bundle,
        '$bundle/bin',
        '$bundle/lib',
        MacOsResourceLayout.installation_lock,
      ])
        path: resource(path),
    };
    for (final file in [
      database,
      '$database-wal',
      '$database-shm',
      '$database-journal',
      installed,
      installed_library,
    ]) {
      final before = resource(file);
      if (!hash_files ||
          before == null ||
          DarwinFileType.from_mode(before.mode) !=
              DarwinFileType.regular_file) {
        paths[file] = before;
        continue;
      }
      final elapsed = Stopwatch()..start();
      final bytes = File(file)
          .openRead()
          .timeout(const Duration(seconds: 20))
          .map((chunk) {
            if (elapsed.elapsed >= const Duration(seconds: 45)) {
              throw TimeoutException('Timed out hashing $file.');
            }
            return chunk;
          });
      final digest = await sha256.bind(bytes).single;
      if (before != resource(file)) {
        throw FileSystemException(
          'Managed file changed while reading it.',
          file,
        );
      }
      paths[file] = (
        device: before.device,
        inode: before.inode,
        mode: before.mode,
        uid: before.uid,
        gid: before.gid,
        digest: digest.toString(),
      );
    }
    return InstallationEvidence(group, member, paths);
  }

  /// Checks installed resources using the existing native policy and WAL header reader.
  Future<void> verify_provisioned(
    FlowStage stage,
    InstallationEvidence evidence,
  ) async {
    final group = evidence.group;
    stage.check('Dedicated Rudra authorization group exists.', group != null);
    stage.check(
      'The intended user belongs to the Rudra group.',
      evidence.member,
    );
    stage.check(
      'Shared directory has the expected ownership and permissions.',
      await _storage.has_data_directory(group!.gid),
    );
    stage.check(
      'Protected runtime parent has the expected ownership and permissions.',
      await _storage.has_runtime_parent(group.gid),
    );
    stage.check(
      'Shared database has the expected ownership and permissions.',
      await _storage.has_database(group.gid),
    );
    SqliteDatabaseProvisioner.verify_wal_header(
      File(MacOsResourceLayout.database_path),
    );
    stage.check('The SQLite header records WAL mode.', true);
    await MacOsRuntimeValidation.require_directory(path: runtime, uid: uid);
    stage.check('The intended user owns the private runtime directory.', true);
    check_bundle(stage, MacOsResourceLayout.bundle_directory);
    stage.check(
      'Persistent machine-wide installation coordination exists.',
      await _ownership.is_provisioned(),
    );
  }

  /// Verifies the owned Unix socket and per-user lock observed for the child.
  Future<void> verify_endpoint(FlowStage stage) async {
    await MacOsRuntimeValidation.require_directory(path: runtime, uid: uid);
    final socket = MacOsStorageValidation.inspect_entry(endpoint);
    stage.check(
      'The native endpoint is a private socket owned by the intended user.',
      socket != null &&
          !socket.has_extended_acl &&
          socket.metadata.type == DarwinFileType.socket &&
          socket.metadata.uid == uid &&
          socket.metadata.permissions == 0x180,
    );
    stage.check(
      'The host created or acquired the private lock.',
      MacOsRuntimeValidation.inspect_lock(path: lock, uid: uid) != null &&
          !lock_available(lock),
    );
  }

  ResourceEvidence? resource(String path) {
    final metadata = _entry(path);
    return metadata == null
        ? null
        : (
            device: metadata.device_id,
            inode: metadata.inode,
            mode: metadata.mode,
            uid: metadata.uid,
            gid: metadata.gid,
            digest: null,
          );
  }

  /// Tries a nonblocking exclusive lock on an existing file without writing it.
  bool lock_available(String path) {
    final native = DarwinFlock();
    final fd = native.try_acquire(
      path,
      mode: DarwinLockMode.exclusive,
      read_only: true,
    );
    if (fd == null) return false;
    native.release(descriptor: fd, path: path);
    return true;
  }

  DarwinStatSnapshot? _entry(String path) =>
      MacOsStorageValidation.inspect_entry(path)?.metadata;

  DarwinDirectoryServices _services(FlowStage stage) => DarwinDirectoryServices(
    run: (executable, arguments) => run_flow_process(
      _start,
      FlowInvocation(executable, arguments),
      stage,
      expected: null,
    ),
  );
}
