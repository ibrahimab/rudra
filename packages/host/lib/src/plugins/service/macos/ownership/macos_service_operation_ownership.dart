import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_sdk/rudra_sdk.dart';

import '../../../../ownership/macos/macos_host_ownership_lease.dart';

import '../configuration/macos_launch_agent_directory_validation.dart';

/// Reports competing native service management ownership.
///
/// Another cooperating process retains exclusive ownership of the
/// managed service operation resource.
///
/// The requested operation must not proceed while this ownership
/// remains unavailable.
///
/// Example:
/// ```dart
/// try {
///   await lifetime.run(execute_service_operation);
/// } on MacOsServiceOperationBusyException catch (error) {
///   print(error.path);
/// }
/// ```
final class MacOsServiceOperationBusyException implements Exception {
  /// Creates a contention failure for the native lock [path].
  const MacOsServiceOperationBusyException(this.path);

  /// Persistent native service coordination resource.
  final String path;

  /// Returns the native contention diagnostic.
  @override
  String toString() => 'Another Rudra service operation is in progress: $path';
}

/// Establishes exclusive service operation ownership across processes.
///
/// Uses a persistent user-owned lock beneath the validated Library
/// directory, independently of host runtime ownership.
///
/// The caller must retain shared machine-wide installation coordination
/// before acquiring this resource in production composition.
///
/// The lock file is never removed during ownership release.
///
/// Ownership coordinates cooperating service management processes.
///
/// Pathname observations before and after acquisition detect observed
/// filesystem replacement, but do not establish the filesystem identity
/// of the acquired native descriptor itself.
///
/// Deliberate concurrent modification by the managed operating-system
/// user remains outside this coordination guarantee.
///
/// The managed host does not acquire this resource during execution.
///
/// Example:
/// ```dart
/// final ownership = MacOsServiceOperationOwnership(
///   validation: validation,
/// );
///
/// final lease = await ownership.acquire();
///
/// try {
///   await execute_service_operation();
/// } finally {
///   await lease.release();
/// }
/// ```
final class MacOsServiceOperationOwnership {
  /// Creates inactive service ownership using [validation].
  ///
  /// No native resources are acquired during construction.
  const MacOsServiceOperationOwnership({
    required MacOsLaunchAgentDirectoryValidation validation,
  }) : _validation = validation;

  /// Managed identity and native directory validation capability.
  final MacOsLaunchAgentDirectoryValidation _validation;

  /// Persistent per-user service management lock filename.
  static const lock_name = '.rudra-service.lock';

  /// Acquires exclusive native service operation ownership.
  ///
  /// Validates the managed identity, Library directory and existing
  /// ownership resource before acquiring native ownership.
  ///
  /// Reobserves the filesystem resources after acquisition to detect
  /// observed directory or lock replacement.
  ///
  /// Returns a lease owning the acquired native descriptor.
  ///
  /// Throws [MacOsServiceOperationBusyException] on contention.
  /// Unsafe native resources and acquisition failures propagate.
  ///
  /// If subsequent validation fails, the acquired descriptor is
  /// released before the acquisition failure propagates.
  Future<HostOwnershipLease> acquire() async {
    final home = await _validation.resolve_home();

    final library = '$home/Library';

    // The Library directory controls the persistent service lock.
    // Validate this boundary before inspecting or creating the lock.
    final original_directory = await _validation.require_directory(
      library,
      require_user_owner: true,
      allow_protective_acl: true,
    );

    final path = '$library/$lock_name';
    final uid = _validation.user.uid;

    // Existing lock resources must satisfy the native security policy
    // before acquisition. An absent resource may be established.
    final original_lock = MacOsRuntimeValidation.inspect_lock(
      path: path,
      uid: uid,
    );

    _validation.require_managed_identity();

    final native = DarwinFlock();

    // Darwin acquires exclusive ownership atomically during open.
    // Competing cooperating processes cannot acquire the same lock
    // resource concurrently.
    final descriptor = native.try_acquire(
      path,
      mode: DarwinLockMode.exclusive,
      file_policy: DarwinLockFilePolicy.create_if_missing,
    );

    if (descriptor == null) {
      throw MacOsServiceOperationBusyException(path);
    }

    // Transfer descriptor disposal responsibility immediately so
    // unsuccessful post-acquisition validation cannot leak ownership.
    final lease = MacOsHostOwnershipLease(
      native: native,
      descriptor: descriptor,
      path: path,
    );

    try {
      await _validate_acquired_resources(
        library: library,
        path: path,
        original_directory: original_directory,
        original_lock: original_lock,
      );

      return lease;
    } catch (_) {
      await lease.release();

      rethrow;
    }
  }

  /// Reobserves the native ownership resources after acquisition.
  ///
  /// [library] identifies the validated containing directory.
  /// [path] identifies the acquired lock's filesystem pathname.
  ///
  /// [original_directory] retains the directory observed before
  /// native acquisition.
  ///
  /// [original_lock] retains the previously existing lock identity,
  /// or null when the lock was absent.
  ///
  /// Requires the caller to retain the acquired native descriptor.
  ///
  /// Throws when the current native resources cannot be validated
  /// or their observed identities are inconsistent.
  Future<void> _validate_acquired_resources({
    required String library,
    required String path,
    required DarwinStatSnapshot original_directory,
    required DarwinStatSnapshot? original_lock,
  }) async {
    final current_directory = await _validation.require_directory(
      library,
      require_user_owner: true,
      allow_protective_acl: true,
    );

    final current_lock = MacOsRuntimeValidation.inspect_lock(
      path: path,
      uid: _validation.user.uid,
    );

    _require_unchanged_ownership_resources(
      path: path,
      original_directory: original_directory,
      current_directory: current_directory,
      original_lock: original_lock,
      current_lock: current_lock,
    );
  }

  /// Confirms consistency between the native ownership observations.
  ///
  /// [path] identifies the ownership resource for diagnostics.
  ///
  /// [original_directory] and [current_directory] must describe
  /// the same containing filesystem entry.
  ///
  /// [original_lock] describes the lock before acquisition.
  /// [current_lock] describes the lock after acquisition.
  ///
  /// Successful acquisition requires an observable current lock.
  /// A previously existing lock must retain its native identity.
  ///
  /// These comparisons validate pathname observations rather than
  /// the filesystem identity of the acquired descriptor itself.
  ///
  /// Throws [FileSystemException] when resource consistency cannot
  /// be established.
  void _require_unchanged_ownership_resources({
    required String path,
    required DarwinStatSnapshot original_directory,
    required DarwinStatSnapshot current_directory,
    required DarwinStatSnapshot? original_lock,
    required DarwinStatSnapshot? current_lock,
  }) {
    if (!_same_entry(original_directory, current_directory)) {
      throw FileSystemException(
        'Service ownership directory changed during acquisition.',
        path,
      );
    }

    // Successful native acquisition must leave an observable
    // ownership resource at the managed pathname.
    if (current_lock == null) {
      throw FileSystemException(
        'Acquired service ownership resource is missing.',
        path,
      );
    }

    // Initial creation is permitted, but a previously observed
    // lock must not be silently replaced by another filesystem entry.
    if (original_lock != null && !_same_entry(original_lock, current_lock)) {
      throw FileSystemException(
        'Service ownership lock changed during acquisition.',
        path,
      );
    }
  }

  /// Compares the native filesystem identities of [first] and [second].
  ///
  /// Returns true when the device and inode identifiers agree.
  ///
  /// Matching identifiers do not establish unchanged file contents
  /// or prove that a particular native descriptor refers to the entry.
  bool _same_entry(DarwinStatSnapshot first, DarwinStatSnapshot second) =>
      first.device_id == second.device_id && first.inode == second.inode;
}
