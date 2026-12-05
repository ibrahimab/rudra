import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_sdk/rudra_sdk.dart';

import '../ownership_rollback.dart';
import 'macos_host_ownership_lease.dart';

/// Establishes one live host per effective macOS user using a Darwin lock.
///
/// Supply the host operation that owns all resources until it returns. Run
/// against provisioned macOS runtime resources.
///
/// ```dart
/// import 'package:rudra_host/rudra_host.dart';
///
/// Future<void> main() async {
///   Future<void> with_ownership(
///     Future<void> Function() run_owned_application,
///   ) async {
///     final lease = await const MacOsHostOwnershipProvider().acquire();
///     // returns: HostOwnershipLease
///     try {
///       await run_owned_application();
///     } finally {
///       await lease.release();
///     }
///   }
/// }
/// ```
final class MacOsHostOwnershipProvider implements HostOwnershipProvider {
  /// Uses the native per-user directory by default.
  ///
  /// [runtime_directory] supplies a private, canonical directory for isolated
  /// composition. Construction does not acquire native resources.
  const MacOsHostOwnershipProvider({this.runtime_directory});

  /// Optional isolated directory for the ownership lock.
  final String? runtime_directory;

  /// Acquires the retained lock in the effective user's private directory.
  ///
  /// Validates the runtime directory before and after open. The descriptor
  /// must identify the validated lock pathname and any previously observed
  /// lock entry before the lease can be returned.
  ///
  /// Throws [HostAlreadyOwnedException] when another instance holds it.
  /// Unsafe runtime resources and native acquisition failures propagate.
  /// If validation and rollback both fail, [OwnershipDisposalException]
  /// carries both errors.
  ///
  /// The returned lease owns the acquired native descriptor until release.
  @override
  Future<HostOwnershipLease> acquire() async {
    final uid = macos_effective_uid();

    final directory =
        runtime_directory ?? MacOsResourceLayout.user_runtime(uid);

    final previous_directory = await MacOsRuntimeValidation.require_directory(
      path: directory,
      uid: uid,
    );

    final path = '$directory/${MacOsResourceLayout.lock_name}';

    final previous_lock = MacOsRuntimeValidation.inspect_lock(
      path: path,
      uid: uid,
    );

    // Darwin locks atomically during open. Require an existing entry when the
    // first inspection found a lock, so opening cannot recreate it.
    final native = DarwinFlock();

    final descriptor = native.try_acquire(
      path,
      mode: DarwinLockMode.exclusive,
      file_policy: previous_lock == null
          ? DarwinLockFilePolicy.create_if_missing
          : DarwinLockFilePolicy.existing,
    );

    if (descriptor == null) {
      throw HostAlreadyOwnedException(os_user_id: macos_user_id(uid));
    }

    final lease = MacOsHostOwnershipLease(
      native: native,
      descriptor: descriptor,
      path: path,
    );
    return run_with_ownership_rollback(lease, () async {
      await MacOsRuntimeValidation.require_acquired_runtime_lock(
        directory: directory,
        path: path,
        uid: uid,
        descriptor: descriptor,
        previous_directory: previous_directory,
        previous_lock: previous_lock,
      );
      return lease;
    });
  }
}
