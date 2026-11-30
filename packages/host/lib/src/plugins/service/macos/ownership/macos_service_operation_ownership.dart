import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_sdk/rudra_sdk.dart';

import '../../../../ownership/macos/macos_host_ownership_lease.dart';

import '../configuration/macos_launch_agent_directory_validation.dart';

/// Reports competing native service management ownership.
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
  /// Validates the managed identity, Library directory, lock
  /// metadata and retained filesystem entry identity.
  ///
  /// Returns a lease owning the acquired native descriptor.
  ///
  /// Throws MacOsServiceOperationBusyException on contention.
  /// Unsafe native resources and acquisition failures propagate.
  Future<HostOwnershipLease> acquire() async {
    final home = await _validation.resolve_home();

    final library = '$home/Library';

    final directory = await _validation.require_directory(
      library,
      require_user_owner: true,
      allow_protective_acl: true,
    );

    final path = '$library/$lock_name';
    final uid = _validation.user.uid;

    final before = MacOsRuntimeValidation.inspect_lock(path: path, uid: uid);

    _validation.require_managed_identity();

    final native = DarwinFlock();

    // Atomic native acquisition prevents cooperating processes
    // from simultaneously retaining exclusive service ownership.
    final descriptor = native.try_acquire(
      path,
      mode: DarwinLockMode.exclusive,
      file_policy: DarwinLockFilePolicy.create_if_missing,
    );

    if (descriptor == null) {
      throw MacOsServiceOperationBusyException(path);
    }

    final lease = MacOsHostOwnershipLease(
      native: native,
      descriptor: descriptor,
      path: path,
    );

    try {
      final current_directory = await _validation.require_directory(
        library,
        require_user_owner: true,
        allow_protective_acl: true,
      );

      final current = MacOsRuntimeValidation.inspect_lock(path: path, uid: uid);

      if (!_same_entry(directory, current_directory) ||
          current == null ||
          (before != null && !_same_entry(before, current))) {
        throw FileSystemException(
          'Service ownership resources changed during acquisition.',
          path,
        );
      }

      return lease;
    } catch (_) {
      await lease.release();
      rethrow;
    }
  }

  /// Compares the native filesystem identities of [first] and [second].
  bool _same_entry(DarwinStatSnapshot first, DarwinStatSnapshot second) =>
      first.device_id == second.device_id && first.inode == second.inode;
}
