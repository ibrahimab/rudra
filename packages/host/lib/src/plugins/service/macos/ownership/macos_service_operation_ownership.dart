import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_sdk/rudra_sdk.dart';

import '../../../../install/host_installation_busy_exception.dart';
import '../../../../ownership/macos/macos_host_ownership_lease.dart';
import '../../../../ownership/ownership_rollback.dart';

import '../configuration/macos_launch_agent_directory_validation.dart';

/// Reports competing native service management ownership.
///
/// Another cooperating process retains exclusive ownership of the
/// managed service operation resource.
///
/// The requested operation must not proceed while this ownership
/// remains unavailable.
///
/// Supply the configured service operation lifetime and the operation it must
/// protect.
///
/// ```dart
/// import 'package:rudra_host/src/plugins/service/lifecycle/service_operation_lifetime.dart';
/// import 'package:rudra_host/src/plugins/service/macos/ownership/macos_service_operation_ownership.dart';
///
/// Future<void> main() async {
///   Future<void> report_service_failure(
///     ServiceOperationLifetime lifetime,
///     Future<void> Function() execute_service_operation,
///   ) async {
///     try {
///       await lifetime.run(execute_service_operation);
///     } on MacOsServiceOperationBusyException catch (error) {
///       print(error.path); // prints: the path of the contested service lock
///     }
///   }
/// }
/// ```
final class MacOsServiceOperationBusyException
    implements HostInstallationBusyException {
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
/// After native open, acquisition revalidates the Library directory and
/// checks the descriptor's security metadata. The descriptor and the current
/// lock pathname must identify the same device and inode. A lock observed
/// before acquisition must identify that entry too.
///
/// These checks describe the entries at the time of inspection. The managed
/// operating-system user can still change pathnames concurrently.
///
/// The managed host does not acquire this resource during execution.
///
/// Supply validation for the same selected macOS user whose service operation
/// the lease protects.
///
/// ```dart
/// import 'package:rudra_host/src/plugins/service/macos/configuration/macos_launch_agent_directory_validation.dart';
/// import 'package:rudra_host/src/plugins/service/macos/ownership/macos_service_operation_ownership.dart';
///
/// Future<void> main() async {
///   Future<void> with_service_lease(
///     MacOsLaunchAgentDirectoryValidation validation,
///     Future<void> Function() execute_service_operation,
///   ) async {
///     final ownership = MacOsServiceOperationOwnership(validation: validation);
///     // returns: MacOsServiceOperationOwnership
///
///     final lease = await ownership.acquire(); // returns: HostOwnershipLease
///
///     try {
///       await execute_service_operation();
///     } finally {
///       await lease.release();
///     }
///   }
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
  static const lock_name = MacOsResourceLayout.service_lock_name;

  /// Inspects the service lock under the administrator's machine lease.
  Future<
    ({String path, DarwinStatSnapshot directory, DarwinStatSnapshot lock})?
  >
  inspect_removal({bool probe = false}) async {
    final home = await _validation.resolve_home();
    final library = '$home/Library';
    if (_validation.inspect_entry(library) == null) return null;
    final directory = await _validation.require_directory(
      library,
      require_user_owner: true,
      allow_protective_acl: true,
    );
    final path = '$library/$lock_name';
    final lock = MacOsRuntimeValidation.inspect_lock(
      path: path,
      uid: _validation.user.uid,
    );
    if (lock == null) return null;
    if (probe) {
      final native = DarwinFlock();
      final descriptor = native.try_acquire(
        path,
        mode: DarwinLockMode.exclusive,
        read_only: true,
      );
      if (descriptor == null) throw MacOsServiceOperationBusyException(path);
      try {
        MacOsRuntimeValidation.require_acquired_lock(
          path: path,
          uid: _validation.user.uid,
          descriptor: descriptor,
          previous: lock,
        );
      } finally {
        native.release(descriptor: descriptor, path: path);
      }
    }
    return (path: path, directory: directory, lock: lock);
  }

  /// Retires the validated lock while the caller excludes service operations.
  ///
  /// The existing descriptor also detects a command using the former
  /// acquisition order (service lock before machine lease).
  Future<void> retire() async {
    final original = await inspect_removal();
    if (original == null) return;

    final native = DarwinFlock();
    final descriptor = native.try_acquire(
      original.path,
      mode: DarwinLockMode.exclusive,
    );
    if (descriptor == null) {
      throw MacOsServiceOperationBusyException(original.path);
    }

    try {
      final current = await inspect_removal();
      if (current == null ||
          !original.directory.is_same_entry(current.directory)) {
        throw FileSystemException(
          'Service ownership directory changed during removal.',
          original.path,
        );
      }
      MacOsRuntimeValidation.require_acquired_lock(
        path: original.path,
        uid: _validation.user.uid,
        descriptor: descriptor,
        previous: original.lock,
      );
      File(original.path).deleteSync();
    } finally {
      native.release(descriptor: descriptor, path: original.path);
    }
  }

  /// Acquires exclusive native service operation ownership.
  ///
  /// Validates the managed identity, Library directory and existing
  /// ownership resource before acquiring native ownership.
  ///
  /// Revalidates the directory and checks the opened lock descriptor
  /// against the validated pathname and any pre-acquisition lock.
  ///
  /// Returns a lease owning the acquired native descriptor.
  ///
  /// Throws [MacOsServiceOperationBusyException] on contention.
  /// Unsafe native resources and acquisition failures propagate.
  ///
  /// If subsequent validation fails, attempts to release the descriptor
  /// before propagating the failure. A failed release preserves both errors
  /// in an [OwnershipDisposalException].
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

    // Darwin acquires the lock atomically during open. Allow creation only
    // when the initial inspection found no entry, so a disappeared lock
    // cannot be silently recreated.
    final descriptor = native.try_acquire(
      path,
      mode: DarwinLockMode.exclusive,
      file_policy: original_lock == null
          ? DarwinLockFilePolicy.create_if_missing
          : DarwinLockFilePolicy.existing,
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

    return run_with_ownership_rollback(lease, () async {
      final current_directory = await _validation.require_directory(
        library,
        require_user_owner: true,
        allow_protective_acl: true,
      );
      if (!original_directory.is_same_entry(current_directory)) {
        throw FileSystemException(
          'Service ownership directory changed during acquisition.',
          library,
        );
      }

      MacOsRuntimeValidation.require_acquired_lock(
        path: path,
        uid: uid,
        descriptor: descriptor,
        previous: original_lock,
      );
      return lease;
    });
  }
}
