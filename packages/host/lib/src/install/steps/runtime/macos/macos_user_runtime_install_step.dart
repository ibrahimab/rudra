import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_sdk/rudra_sdk.dart';

import '../../../../ownership/macos/macos_host_ownership_lease.dart';
import '../../../../ownership/ownership_rollback.dart';
import '../../../../storage/macos/macos_authorized_group.dart';
import '../../../../storage/macos/macos_storage_validation.dart';
import '../../../macos/macos_installation_context.dart';
import '../../storage/macos/macos_group_membership_install_step.dart';
import '../../storage/macos/macos_shared_storage_install_steps.dart';

/// Establishes the intended user's private native runtime directory.
///
/// The administrator establishes the directory, but the intended
/// operating-system user owns it.
///
/// Native host ownership and communication remain responsible for
/// creating their respective lock and socket resources.
///
/// The caller must retain exclusive machine-wide installation
/// ownership throughout mutation and subsequent verification.
///
/// Uninstallation removes only an empty runtime directory or one
/// containing a validated, inactive host ownership lock.
///
/// Example:
/// ```dart
/// final step = MacOsUserRuntimeInstallStep(
///   context: context,
///   directory_services: DarwinDirectoryServices(),
/// );
///
/// final inspection = await step.inspect(
///   HostInstallOperation.install,
/// );
/// ```
final class MacOsUserRuntimeInstallStep implements HostInstallStep {
  /// Creates an inactive private runtime installation contribution.
  ///
  /// [context] identifies the explicitly resolved intended user.
  /// [directory_services] supplies native identity and authorization.
  /// [validation] defines the managed shared storage boundary.
  ///
  /// Production uses the default storage validation. Alternative
  /// layouts support trusted isolated composition and native tests.
  const MacOsUserRuntimeInstallStep({
    required MacOsInstallationContext context,
    required DarwinDirectoryServices directory_services,
    MacOsStorageValidation validation = const MacOsStorageValidation(),
  }) : _context = context,
       _directory_services = directory_services,
       _validation = validation;

  /// Explicitly resolved intended runtime owner.
  final MacOsInstallationContext _context;

  /// Native identity and authorization capability.
  final DarwinDirectoryServices _directory_services;

  /// Shared storage layout and validation capability.
  final MacOsStorageValidation _validation;

  /// Stable installation responsibility identifier.
  static const step_id = 'runtime.user_directory';

  /// Absolute runtime directory for the intended numeric user.
  String get runtime_directory =>
      '${_validation.runtime_directory}/${_context.user.uid}';

  /// Absolute host ownership lock location for the intended user.
  String get _lock_path =>
      '$runtime_directory/${MacOsResourceLayout.lock_name}';

  /// Returns the registered installation responsibility.
  @override
  String get id => step_id;

  /// Requires shared runtime storage and intended-user authorization.
  @override
  Set<String> get prerequisites => const {
    MacOsRuntimeParentInstallStep.step_id,
    MacOsGroupMembershipInstallStep.step_id,
  };

  /// Inspects the private runtime resource for [operation].
  ///
  /// Returns satisfied, change-required or blocked evidence.
  ///
  /// Initial installation planning permits absent prerequisite
  /// resources that preceding steps will establish.
  ///
  /// Removal rejects unexpected directory contents without
  /// modifying them.
  ///
  /// Does not acquire native ownership or mutate resources.
  @override
  Future<HostInstallInspection> inspect(HostInstallOperation operation) async {
    try {
      final resource = await _inspect_directory();

      if (operation == HostInstallOperation.install) {
        return HostInstallInspection(
          disposition: resource == null
              ? HostInstallDisposition.change_required
              : HostInstallDisposition.satisfied,
          description: resource == null
              ? 'The private runtime directory must be established.'
              : 'The private runtime directory is established.',
        );
      }

      if (resource == null) {
        return const HostInstallInspection(
          disposition: HostInstallDisposition.satisfied,
          description: 'The private runtime directory is absent.',
        );
      }

      _inspect_removable_contents();

      return const HostInstallInspection(
        disposition: HostInstallDisposition.change_required,
        description: 'The private runtime directory requires removal.',
      );
    } on Exception catch (error) {
      return HostInstallInspection(
        disposition: HostInstallDisposition.blocked,
        description: error.toString(),
      );
    }
  }

  /// Establishes the intended user's private runtime directory.
  ///
  /// Requires administrator authorization, established shared
  /// runtime storage and verified intended-user membership.
  ///
  /// Existing valid directories remain unchanged. Existing unsafe
  /// entries are rejected without repair or replacement.
  ///
  /// Native inspection and mutation failures propagate.
  @override
  Future<void> install() async {
    if (await _inspect_directory() != null) {
      return;
    }

    _require_administrator();

    final group = await MacOsAuthorizedGroup.resolve(_directory_services);

    if (group == null || !await _validation.has_runtime_parent(group.gid)) {
      throw FileSystemException(
        'The prerequisite runtime parent is missing.',
        _validation.runtime_directory,
      );
    }

    await _context.validate(_directory_services);

    final groups = await _directory_services.group_ids(_context.user.name);

    if (!groups.contains(group.gid)) {
      throw FileSystemException(
        'The intended runtime user is not authorized.',
        runtime_directory,
      );
    }

    // Create a private administrator-owned directory first.
    // Do not use mkdir -p, which could adopt an existing entry.
    await _execute('/bin/mkdir', [
      '-m',
      MacOsRuntimeValidation.directory_permissions
          .toRadixString(8)
          .padLeft(4, '0'),
      runtime_directory,
    ]);

    final created = await MacOsRuntimeValidation.require_directory(
      path: runtime_directory,
      uid: _validation.administrator_uid,
    );

    // Resolve the intended identity again before transferring
    // ownership of the newly established private resource.
    await _context.validate(_directory_services);

    final user = _context.user;

    await _execute('/usr/sbin/chown', [
      '-h',
      '${user.uid}:${user.primary_gid}',
      runtime_directory,
    ]);

    final established = await MacOsRuntimeValidation.require_directory(
      path: runtime_directory,
      uid: user.uid,
    );

    _require_same_entry(created, established);

    if (established.gid != user.primary_gid) {
      throw FileSystemException(
        'Unable to establish the intended runtime group.',
        runtime_directory,
      );
    }
  }

  /// Removes the intended user's private runtime directory.
  ///
  /// Requires administrator authorization and exclusive
  /// machine-wide installation ownership.
  ///
  /// An existing ownership lock must be validated and exclusively
  /// acquired before removal.
  ///
  /// Sockets, unexpected entries and incompatible resources
  /// block removal. Recursive deletion is never performed.
  ///
  /// Native inspection, contention and removal failures propagate.
  @override
  Future<void> uninstall() async {
    final directory = await _inspect_directory();

    if (directory == null) {
      return;
    }

    _require_administrator();

    final lock = _inspect_removable_contents();

    if (lock != null) {
      await _remove_inactive_lock(directory: directory, lock: lock);

      return;
    }

    await _remove_empty_directory(directory);
  }

  /// Inspects the intended user's private runtime directory.
  ///
  /// Returns null when the directory or its provisioning
  /// prerequisites are absent.
  ///
  /// Revalidates the intended native identity and administrator
  /// storage boundary before inspecting the managed resource.
  Future<DarwinStatSnapshot?> _inspect_directory() async {
    await _context.validate(_directory_services);

    await _validation.validate_ancestor_boundary();

    final group = await MacOsAuthorizedGroup.resolve(_directory_services);

    if (!await _validation.has_runtime_parent(group?.gid)) {
      return null;
    }

    if (MacOsStorageValidation.inspect_entry(runtime_directory) == null) {
      return null;
    }

    return MacOsRuntimeValidation.require_directory(
      path: runtime_directory,
      uid: _context.user.uid,
    );
  }

  /// Inspects the private directory's removable contents.
  ///
  /// Returns validated lock metadata when the ownership lock
  /// exists, or null when the directory is empty.
  ///
  /// Throws [FileSystemException] for sockets, unexpected entries,
  /// symbolic links or unsafe ownership locks.
  ///
  /// Does not acquire ownership or delete resources.
  DarwinStatSnapshot? _inspect_removable_contents() {
    DarwinStatSnapshot? lock;

    for (final entry in Directory(
      runtime_directory,
    ).listSync(followLinks: false)) {
      if (entry.path != _lock_path) {
        throw FileSystemException(
          'Unexpected runtime resource prevents removal.',
          entry.path,
        );
      }

      lock = MacOsRuntimeValidation.inspect_lock(
        path: _lock_path,
        uid: _context.user.uid,
      );

      if (lock == null) {
        throw FileSystemException(
          'Runtime ownership lock changed during inspection.',
          _lock_path,
        );
      }
    }

    return lock;
  }

  /// Removes a validated inactive ownership lock and its directory.
  ///
  /// [directory] and [lock] identify the previously observed
  /// native resources.
  ///
  /// Acquires the existing lock without creating a new file.
  /// Checks the descriptor against the last validated pathname observation
  /// and retains ownership throughout lock and directory removal.
  ///
  /// Throws [FileSystemException] for contention or incompatible
  /// resource changes.
  Future<void> _remove_inactive_lock({
    required DarwinStatSnapshot directory,
    required DarwinStatSnapshot lock,
  }) async {
    final native = DarwinFlock();

    final descriptor = native.try_acquire(
      _lock_path,
      mode: DarwinLockMode.exclusive,
      file_policy: DarwinLockFilePolicy.existing,
    );

    if (descriptor == null) {
      throw FileSystemException(
        'The intended user retains active host ownership.',
        _lock_path,
      );
    }

    final lease = MacOsHostOwnershipLease(
      native: native,
      descriptor: descriptor,
      path: _lock_path,
    );
    await run_with_ownership_rollback(lease, () async {
      final current_directory = await _inspect_directory();

      if (current_directory == null) {
        throw FileSystemException(
          'Runtime directory disappeared during removal.',
          runtime_directory,
        );
      }

      _require_same_entry(directory, current_directory);

      final current_lock = _inspect_removable_contents();

      if (current_lock == null) {
        throw FileSystemException(
          'Runtime ownership lock disappeared during removal.',
          _lock_path,
        );
      }

      _require_same_entry(lock, current_lock);

      // Repeated pathname observations can agree even if open acquired a
      // different entry. Check the descriptor before removing the pathname.
      MacOsRuntimeValidation.require_acquired_lock(
        path: _lock_path,
        uid: _context.user.uid,
        descriptor: descriptor,
        previous: current_lock,
      );

      // Remove only the validated ownership entry. The acquired
      // descriptor continues retaining its kernel lock until closed.
      File(_lock_path).deleteSync();

      await _remove_empty_directory(directory);
    });
    await lease.release();
  }

  /// Removes the previously observed empty runtime [directory].
  ///
  /// Revalidates identity and directory contents before removal.
  ///
  /// Native rmdir rejects nonempty directories, including entries
  /// introduced after inspection. No recursive deletion is used.
  Future<void> _remove_empty_directory(DarwinStatSnapshot directory) async {
    final current = await _inspect_directory();

    if (current == null) {
      throw FileSystemException(
        'Runtime directory disappeared during removal.',
        runtime_directory,
      );
    }

    _require_same_entry(directory, current);

    if (Directory(runtime_directory).listSync(followLinks: false).isNotEmpty) {
      throw FileSystemException(
        'Runtime directory is not empty.',
        runtime_directory,
      );
    }

    await _execute('/bin/rmdir', [runtime_directory]);
  }

  /// Requires the configured administrator's effective identity.
  ///
  /// Throws [FileSystemException] without attempting privilege
  /// escalation when the caller lacks authorization.
  void _require_administrator() {
    if (macos_effective_uid() != _validation.administrator_uid) {
      throw FileSystemException(
        'Runtime provisioning requires administrator authorization.',
        runtime_directory,
      );
    }
  }

  /// Verifies that [current] identifies the same filesystem entry
  /// as [original].
  ///
  /// Throws [FileSystemException] when device or inode identity
  /// has changed.
  void _require_same_entry(
    DarwinStatSnapshot original,
    DarwinStatSnapshot current,
  ) {
    if (original.device_id != current.device_id ||
        original.inode != current.inode) {
      throw FileSystemException(
        'Native runtime resource identity changed.',
        runtime_directory,
      );
    }
  }

  /// Executes the native [executable] with explicit [arguments].
  ///
  /// Does not invoke a shell or attempt privilege escalation.
  ///
  /// Throws [FileSystemException] for unsuccessful exit statuses.
  /// Native process creation failures propagate.
  Future<void> _execute(String executable, List<String> arguments) async {
    final result = await Process.run(executable, arguments, runInShell: false);

    if (result.exitCode != 0) {
      throw FileSystemException(
        'Native runtime provisioning failed.',
        runtime_directory,
        OSError(
          '$executable: ${result.stderr.toString().trim()}',
          result.exitCode,
        ),
      );
    }
  }
}
