import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';

import '../../install/host_installation_busy_exception.dart';
import '../ownership_rollback.dart';

import 'macos_installation_lease.dart';

/// Indicates that another operation holds an incompatible native lock.
///
/// Contention is reported immediately rather than blocking indefinitely.
///
/// A shared host lease and an exclusive installer lease cannot coexist. The
/// conflicting acquisition reports the lock path for diagnostics.
///
/// On a provisioned macOS host, the installer ownership boundary reports the
/// lock path when it cannot acquire the lease.
///
/// Example:
/// ```dart
/// try {
///   final lease = await const MacOsInstallationOwnership().acquire_installer();
///   // returns: MacOsInstallationLease
///   await lease.release();
/// } on MacOsInstallationBusyException catch (error) {
///   final contested_lock = error.path;
/// }
/// ```
final class MacOsInstallationBusyException
    implements HostInstallationBusyException {
  /// Describes contention at [path] for the requested [mode].
  const MacOsInstallationBusyException({
    required this.path,
    required this.mode,
  });

  /// Machine-wide coordination resource.
  final String path;

  /// Requested lock mode that could not be acquired.
  final DarwinLockMode mode;

  /// Formats the contested installation ownership boundary for operator
  /// diagnostics.
  @override
  String toString() =>
      'Rudra installation coordination is busy: '
      '${mode.name} ownership unavailable at $path. '
      'Stop all Rudra hosts and finish other lifecycle commands before retrying.';
}

/// Coordinates administrator installation with native host execution.
///
/// Independent hosts may retain shared leases concurrently.
/// Installation requires exclusive ownership.
///
/// Construction does not inspect, create or acquire resources.
///
/// Production uses an administrator-controlled lock location.
/// Alternative locations are intended for trusted isolated composition.
///
/// `run_owned_application` is the host operation supplied by composition. It
/// must dispose of its resources before it returns. Run against provisioned
/// macOS runtime resources.
///
/// Example:
/// ```dart
/// const ownership = MacOsInstallationOwnership();
/// final lease = await ownership.acquire_host(); // returns: MacOsInstallationLease
///
/// try {
///   await run_owned_application();
/// } finally {
///   await lease.release();
/// }
/// ```
final class MacOsInstallationOwnership {
  /// Configures machine-wide installation coordination.
  ///
  /// [lock_path] identifies the persistent coordination file.
  /// [administrator_uid] identifies the trusted resource owner and
  /// the identity permitted to establish or exclusively acquire it.
  ///
  /// Production composition uses the defaults. Overrides support
  /// isolated native tests without administrator privileges.
  const MacOsInstallationOwnership({
    this.lock_path = MacOsResourceLayout.installation_lock,
    this.administrator_uid = 0,
  });

  /// Persistent native coordination resource location.
  final String lock_path;

  /// Trusted administrator identity for this resource.
  final int administrator_uid;

  /// POSIX 0644 for the persistent coordination file.
  ///
  /// Only the administrator may modify the file. Unprivileged
  /// host processes may open it for shared lock acquisition.
  static const _lock_permissions =
      DarwinMode.owner_read_write |
      DarwinMode.group_read |
      DarwinMode.other_read;

  /// Permission bits permitting non-owner directory modification.
  ///
  /// The coordination parent must not allow group members or
  /// other users to replace the retained lock resource.
  static const _untrusted_directory_write =
      DarwinMode.group_write | DarwinMode.other_write;

  /// Darwin ENOENT, identifying an absent filesystem entry.
  static const _entry_missing = 2;

  /// Inspects the persistent machine-wide coordination resource.
  ///
  /// Returns false when the coordination file is absent.
  ///
  /// Throws [FileSystemException] for unsafe native resources or
  /// unavailable metadata.
  ///
  /// Does not create, acquire or modify the coordination file.
  Future<bool> is_provisioned() async {
    final native = DarwinLStat();

    await _validate_parent(native);

    return _inspect_existing_lock(native) != null;
  }

  /// Probes removal ownership without creating a coordination file.
  Future<void> inspect_removal_ownership() async {
    if (!await is_provisioned()) return;
    final native = DarwinFlock();
    final descriptor = native.try_acquire(
      lock_path,
      mode: DarwinLockMode.exclusive,
      read_only: true,
    );
    if (descriptor == null) {
      throw MacOsInstallationBusyException(
        path: lock_path,
        mode: DarwinLockMode.exclusive,
      );
    }
    try {
      final metadata = DarwinLStat();
      await _validate_parent(metadata);
      _require_acquired_lock(metadata, descriptor: descriptor, previous: null);
    } finally {
      native.release(descriptor: descriptor, path: lock_path);
    }
  }

  /// Unlinks the validated coordination entry as the final removal action.
  ///
  /// Once unlinked, a new installer can establish a new lease. The caller
  /// must finish all resource changes and verification before retirement.
  /// Acquirers revalidate the opened descriptor against the current pathname,
  /// so a descriptor for the retired inode cannot authorize subsequent work.
  Future<void> retire(MacOsInstallationLease lease) async {
    if (lease.mode != DarwinLockMode.exclusive ||
        macos_effective_uid() != administrator_uid) {
      throw StateError('Coordination retirement requires installer ownership.');
    }
    final metadata = DarwinLStat();
    await _validate_parent(metadata);
    _require_acquired_lock(
      metadata,
      descriptor: lease.descriptor,
      previous: null,
    );
    File(lock_path).deleteSync();
  }

  /// Acquires shared ownership for native host execution.
  ///
  /// Requires an existing, validated coordination file.
  /// Does not create or modify native resources.
  ///
  /// Throws [MacOsInstallationBusyException] during installation
  /// contention and [FileSystemException] for unsafe resources.
  Future<MacOsInstallationLease> acquire_host() =>
      _acquire(DarwinLockMode.shared);

  /// Acquires exclusive ownership for administrator installation.
  ///
  /// Requires the configured administrator's effective identity.
  /// May establish the persistent coordination file on first use.
  ///
  /// Throws [MacOsInstallationBusyException] when another host or
  /// installer holds incompatible ownership.
  ///
  /// Unsafe resources and native operation failures propagate.
  Future<MacOsInstallationLease> acquire_installer() async {
    if (macos_effective_uid() != administrator_uid) {
      throw FileSystemException(
        'Rudra installation requires administrator authorization.',
        lock_path,
      );
    }

    return _acquire(DarwinLockMode.exclusive);
  }

  /// Acquires and verifies the requested native coordination resource.
  ///
  /// The trusted parent must retain its observed identity through open.
  /// The lock descriptor and pathname must pass the same security checks
  /// and identify the same entry before ownership can be returned.
  ///
  /// Post-acquisition validation failures trigger rollback.
  Future<MacOsInstallationLease> _acquire(DarwinLockMode mode) async {
    final metadata = DarwinLStat();

    final previous_parent = await _validate_parent(metadata);
    final previous = _inspect_existing_lock(metadata);
    final missing = previous == null;

    if (missing && mode == DarwinLockMode.shared) {
      throw FileSystemException(
        'Rudra installation coordination has not been provisioned.',
        lock_path,
      );
    }

    final native = DarwinFlock();

    // First-use creation must never adopt an entry created between
    // inspection and native acquisition.
    final descriptor = native.try_acquire(
      lock_path,
      mode: mode,
      file_policy: missing
          ? DarwinLockFilePolicy.create_new
          : DarwinLockFilePolicy.existing,
    );

    if (descriptor == null) {
      throw MacOsInstallationBusyException(path: lock_path, mode: mode);
    }

    final lease = MacOsInstallationLease(
      native: native,
      descriptor: descriptor,
      path: lock_path,
      mode: mode,
    );

    return run_with_ownership_rollback(lease, () async {
      final current_parent = await _validate_parent(metadata);
      if (!previous_parent.is_same_entry(current_parent)) {
        throw FileSystemException(
          'Rudra installation coordination parent changed during acquisition.',
          lock_path,
        );
      }

      final acquired = _require_acquired_lock(
        metadata,
        descriptor: descriptor,
        previous: previous,
        newly_created: missing,
      );
      if (missing) {
        // Only exclusive creation may establish the final mode. Changing
        // permissions on the descriptor cannot chmod a pathname replacement.
        native.set_permissions(
          descriptor: descriptor,
          path: lock_path,
          permissions: _lock_permissions,
        );
        // Confirm the final mode and recheck identity after the change.
        _require_acquired_lock(
          metadata,
          descriptor: descriptor,
          previous: acquired,
        );
      }

      return lease;
    });
  }

  /// Verifies the trusted parent of the coordination file.
  ///
  /// Rejects symbolic paths, extended ACLs and directories that
  /// permit non-administrative resource replacement. Returns the native
  /// directory identity for comparison after open.
  Future<DarwinStatSnapshot> _validate_parent(DarwinLStat native) async {
    if (!lock_path.startsWith('/') || lock_path.contains('\u0000')) {
      throw ArgumentError.value(
        lock_path,
        'lock_path',
        'Expected an absolute native lock path.',
      );
    }

    final parent = File(lock_path).parent;
    final security = native.inspect_security(parent.path);
    final metadata = security.metadata;

    if (security.has_extended_acl ||
        metadata.type != DarwinFileType.directory ||
        metadata.uid != administrator_uid ||
        (metadata.permissions & _untrusted_directory_write) != 0 ||
        await parent.resolveSymbolicLinks() != parent.path) {
      throw FileSystemException(
        'Rudra requires a protected administrator-owned lock parent.',
        parent.path,
      );
    }
    return metadata;
  }

  /// Reads and validates the persistent lock, treating only ENOENT as absent.
  DarwinStatSnapshot? _inspect_existing_lock(DarwinLStat native) {
    try {
      return _validate_lock(native.inspect_security(lock_path));
    } on FileSystemException catch (error) {
      if (error.osError?.errorCode == _entry_missing) {
        return null;
      }
      rethrow;
    }
  }

  /// Checks the validated pathname against the held [descriptor] and
  /// [previous] observation. Returns security-checked descriptor metadata.
  ///
  /// The exclusive creation path uses the restricted creation mode for both
  /// observations until the descriptor has been set to its final permissions.
  DarwinStatSnapshot _require_acquired_lock(
    DarwinLStat native, {
    required int descriptor,
    required DarwinStatSnapshot? previous,
    bool newly_created = false,
  }) {
    final current = _validate_lock(
      native.inspect_security(lock_path),
      newly_created: newly_created,
    );
    if (previous != null && !previous.is_same_entry(current)) {
      throw FileSystemException(
        'Rudra installation coordination resource changed.',
        lock_path,
      );
    }

    final opened = _validate_lock(
      native.inspect_descriptor_security(descriptor, path: lock_path),
      newly_created: newly_created,
      source: 'opened ',
    );
    if (!opened.is_same_entry(current)) {
      throw FileSystemException(
        'Rudra installation descriptor does not match the coordination entry.',
        lock_path,
      );
    }
    return opened;
  }

  /// Applies the installation lock policy to pathname or descriptor metadata.
  ///
  /// [newly_created] permits initial owner-only permissions restricted by
  /// the process umask. Existing resources must already have the final mode.
  /// [source] distinguishes pathname and descriptor failures in diagnostics.
  DarwinStatSnapshot _validate_lock(
    DarwinSecuritySnapshot security, {
    bool newly_created = false,
    String source = '',
  }) {
    final metadata = security.metadata;

    final valid_permissions = newly_created
        ? (metadata.permissions & ~DarwinMode.owner_read_write) == 0
        : metadata.permissions == _lock_permissions;

    if (security.has_extended_acl ||
        metadata.type != DarwinFileType.regular_file ||
        metadata.uid != administrator_uid ||
        metadata.links != 1 ||
        !valid_permissions) {
      throw FileSystemException(
        'Invalid ${source}Rudra installation coordination resource.',
        lock_path,
      );
    }

    return metadata;
  }
}
