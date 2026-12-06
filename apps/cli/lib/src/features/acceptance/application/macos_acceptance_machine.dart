import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
// Trusted development tooling reuses the production native validators.
import 'package:rudra_host/src/install/steps/executable/host_executable_bundle.dart';
import 'package:rudra_host/src/install/steps/executable/macos/macos_executable_bundle_provisioner.dart';
import 'package:rudra_host/src/ownership/macos/macos_installation_ownership.dart';
import 'package:rudra_host/src/storage/macos/macos_authorized_group.dart';
import 'package:rudra_host/src/storage/macos/macos_storage_validation.dart';
import 'package:rudra_persistence_sqlite/rudra_persistence_sqlite.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';

import 'flow_processes.dart';
import 'flow_report.dart';

/// Identity and contents of a known managed entry, without following links.
///
/// Compare evidence for the same managed path before and after a rejected
/// installation. Identity and content observations help distinguish a preserved
/// resource from a replacement.
typedef ResourceEvidence = ({
  int device,
  int inode,
  int mode,
  int uid,
  int gid,
  String? digest,
});

/// Read-only observations used around native operations.
///
/// Capture the selected user's runtime and shared installation observations
/// around a native acceptance stage, then compare them under that scenario's
/// contract.
///
/// A null entry records that the managed path was observed to be absent.
///
/// Example:
/// ```dart
/// const evidence = InstallationEvidence(null, false, {
///   MacOsResourceLayout.executable_path: null,
/// });
/// assert(evidence.fresh);
/// ```
final class InstallationEvidence {
  /// Records [group], intended user [member] status, and managed [paths].
  /// A null entry means native observation established absence.
  const InstallationEvidence(this.group, this.member, this.paths);

  /// Dedicated group identity or null if absent.
  final DarwinGroupIdentity? group;

  /// Whether the intended account belongs to the dedicated group.
  final bool member;

  /// Native observations keyed by canonical production path.
  final Map<String, ResourceEvidence?> paths;

  /// Whether group and all managed entries are absent.
  bool get fresh =>
      group == null && paths.values.every((entry) => entry == null);

  /// Compares [other] against this snapshot, excluding only paths in [except].
  /// Group identity and membership are always compared.
  bool same_as(InstallationEvidence other, {Set<String> except = const {}}) =>
      group == other.group &&
      member == other.member &&
      paths.entries.every(
        (entry) =>
            except.contains(entry.key) || entry.value == other.paths[entry.key],
      );
}

/// Native observations for the concrete macOS installation acceptance flow.
///
/// On a disposable supported machine, the flow calls the native observer around
/// product commands to check filesystem and account evidence that exit codes
/// cannot establish.
///
/// Run preflight as the intended non-root macOS user before reading the
/// machine's runtime path.
///
/// Example:
/// ```dart
/// final processes = FlowProcesses(Directory.current);
/// final machine = MacOsAcceptanceMachine(processes.start);
/// await machine.preflight(FlowStage('preflight'), authorized: false);
/// final runtime_path = machine.runtime;
/// ```
class MacOsAcceptanceMachine {
  /// Creates a read-only macOS observer using [_start] for bounded native
  /// commands. Call [preflight] before requesting user-specific paths.
  MacOsAcceptanceMachine(this._start);

  /// Process start capability shared with the acceptance runner.
  final StartFlowChild _start;

  /// Production policy for shared storage and its protected parent.
  static const _storage = MacOsStorageValidation();

  /// Production policy for persistent machine-wide coordination.
  static const _ownership = MacOsInstallationOwnership();

  /// Production source-layout and ancestry validator.
  static const _bundle_provisioner = MacOsExecutableBundleProvisioner();

  /// Relative location of the dylib in a compiled macOS bundle.
  static const sqlite_library =
      '${MacOsResourceLayout.library_relative_path}/libsqlite3.dylib';

  /// Canonical executable used by relocated production operations.
  static const installed = MacOsResourceLayout.executable_path;

  /// Expected path in the owned foreground host’s mapped images.
  static const installed_library =
      '${MacOsResourceLayout.bundle_directory}/$sqlite_library';

  /// Effective non-root account resolved and matched during preflight.
  late DarwinUserIdentity _user;
  late String _service_lock;

  /// Short Directory Services name passed explicitly to the installer.
  String get username => _user.name;

  /// Native effective identity used to derive private runtime paths.
  int get uid => _user.uid;

  /// Canonical private runtime directory for [uid].
  String get runtime => MacOsResourceLayout.user_runtime(uid);

  /// Ownership lock in the intended user’s private runtime.
  String get lock => '$runtime/${MacOsResourceLayout.lock_name}';

  /// Unix endpoint in the intended user’s private runtime.
  String get endpoint => '$runtime/${MacOsResourceLayout.socket_name}';

  /// Runtime and service coordination paths checked by guarded removal.
  Set<String> get private_paths => {runtime, lock, endpoint, service_lock};

  /// The managed user's service operation coordination path.
  String get service_lock => _service_lock;

  /// Checks system tools, native identity, trusted destinations and ownership.
  ///
  /// [stage] receives native and subprocess evidence. [authorized] enables
  /// checking that the sudo executable exists. Missing or incompatible
  /// prerequisites raise [FlowBlocked]; native inspection errors propagate.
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
      '/bin/cp',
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
    final home = await DarwinHomeDirectory().resolve(_user);
    _service_lock = '$home/Library/${MacOsResourceLayout.service_lock_name}';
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

    // Include the legacy launcher so acceptance detects hosts from older checkouts.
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
  ///
  /// [bundle] is the absolute source or installed path. [stage] records and
  /// rejects a missing executable, missing library or incompatible file type.
  void check_bundle(FlowStage stage, String bundle) {
    final executable = _entry(
      '$bundle/${MacOsResourceLayout.executable_relative_path}',
    );
    final library = _entry('$bundle/$sqlite_library');
    stage.check(
      'The bundle contains a nonempty executable at ${MacOsResourceLayout.executable_relative_path}.',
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

  /// Checks the existing durable [path] before creating an artifact below it.
  ///
  /// The native installer validates the same source ancestor chain. Known
  /// temporary paths and Rudra's production data tree are outside retention.
  /// Throws [FlowBlocked] for unsafe destinations and writes no resources.
  void validate_artifact_parent(String path) {
    final temporary = Directory.systemTemp.resolveSymbolicLinksSync();
    const data = MacOsResourceLayout.data_directory;
    if (path == temporary ||
        path.startsWith('$temporary/') ||
        path == data ||
        path.startsWith('$data/')) {
      throw const FlowBlocked(
        'Select a durable directory outside temporary and production data paths.',
      );
    }
    _bundle_provisioner.validate_source_ancestors(
      path: '$path/bundle',
      source_uid: uid,
    );
    final metadata = _entry(path);
    const owner_access = DarwinMode.owner_read_write | DarwinMode.owner_execute;
    if (metadata == null ||
        metadata.uid != uid ||
        (metadata.permissions & owner_access) != owner_access) {
      throw const FlowBlocked(
        'The intended user needs owner access to the retention directory.',
      );
    }
  }

  /// Records the full layout and file hashes of a trusted source [bundle].
  ///
  /// The installer rejects unsafe paths, links and overlap with the installed
  /// bundle before any bytes are read. Directories have null fingerprints.
  /// Native validation, file I/O and hashing deadlines propagate to the caller.
  Future<Map<String, String?>> fingerprint_bundle(String bundle) async {
    final entries = _bundle_provisioner.inspect_source(
      HostExecutableBundle(directory: Directory(bundle)),
    );
    final paths = entries.keys.where((path) => path.isNotEmpty).toList()
      ..sort();
    return {
      for (final path in paths)
        path: entries[path]!.type == DarwinFileType.regular_file
            ? await _fingerprint_file('$bundle/$path')
            : null,
    };
  }

  /// Captures the exact managed paths, including retained SQLite file bytes.
  ///
  /// [stage] receives native command evidence. [hash_files] controls whether
  /// regular files are opened for SHA-256 evidence or observed as metadata only.
  /// An observation failure propagates. SQLite files are read as plain bytes.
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
        '$bundle${MacOsResourceLayout.retired_bundle_suffix}',
        '$bundle${MacOsResourceLayout.removal_receipt_suffix}',
        '$bundle${MacOsResourceLayout.removal_receipt_suffix}.tmp',
        '$bundle/${MacOsResourceLayout.library_relative_path}',
        '$bundle/${MacOsResourceLayout.login_agent_path}',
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
      final digest = await _fingerprint_file(file);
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
        digest: digest,
      );
    }
    return InstallationEvidence(group, member, paths);
  }

  /// Checks installed resources using the existing native policy and WAL header reader.
  ///
  /// [evidence] gives native group observations. [stage] records provisioning
  /// assertions. A validation failure prevents the stage from passing.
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
  ///
  /// [stage] records private runtime, endpoint and held lock assertions.
  /// A missing or insecure resource fails the stage.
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

  /// Inspects [path] without following a final symbolic link.
  ///
  /// Returns null only for a missing entry and propagates other native errors.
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
  ///
  /// [path] must be an existing validated lock. Returns false on contention
  /// and releases a successful probe immediately. Native failures propagate.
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

  /// Reads metadata at [path] through the shared fail-closed native inspector.
  DarwinStatSnapshot? _entry(String path) =>
      MacOsStorageValidation.inspect_entry(path)?.metadata;

  /// Hashes a regular file at [path] with inactivity and elapsed deadlines.
  ///
  /// Metadata is observed on both sides of the read to detect changes. A
  /// caller still needs the installer to revalidate a source at point of use.
  Future<String> _fingerprint_file(String path) async {
    final before = _entry(path);
    if (before == null || before.type != DarwinFileType.regular_file) {
      throw FileSystemException('Expected a regular file for hashing.', path);
    }
    final elapsed = Stopwatch()..start();
    final bytes = File(path)
        .openRead()
        .timeout(const Duration(seconds: 20))
        .map((chunk) {
          if (elapsed.elapsed >= const Duration(seconds: 45)) {
            throw TimeoutException('Timed out hashing $path.');
          }
          return chunk;
        });
    final digest = await sha256.bind(bytes).single;
    final after = _entry(path);
    if (after == null ||
        before.device_id != after.device_id ||
        before.inode != after.inode ||
        before.mode != after.mode ||
        before.uid != after.uid ||
        before.gid != after.gid ||
        before.logical_size_bytes != after.logical_size_bytes ||
        before.modification_time.seconds != after.modification_time.seconds ||
        before.modification_time.nanoseconds !=
            after.modification_time.nanoseconds) {
      throw FileSystemException('File changed while reading it.', path);
    }
    return digest.toString();
  }

  /// Binds Directory Services to bounded commands reported in [stage].
  DarwinDirectoryServices _services(FlowStage stage) => DarwinDirectoryServices(
    run: (executable, arguments) => run_flow_process(
      _start,
      FlowInvocation(executable, arguments),
      stage,
      expected: null,
    ),
  );
}
