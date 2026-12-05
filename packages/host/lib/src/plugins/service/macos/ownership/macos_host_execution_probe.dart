import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';

import '../../../../ownership/macos/macos_host_ownership_lease.dart';
import '../../../../ownership/ownership_rollback.dart';

/// Observes whether exclusive native host execution is already owned.
///
/// This capability does not identify the owning process or establish
/// authenticated application connectivity.
///
/// Any temporary acquisition is released before returning.
///
/// The caller must retain compatible machine-wide coordination.
///
/// The probe observes ownership at a particular point in time.
/// It does not reserve future host execution or guarantee that
/// subsequent native activation will acquire host ownership.
///
/// Run on macOS with the intended user’s runtime resources provisioned.
///
/// ```dart
/// import 'package:rudra_host/src/plugins/service/macos/ownership/macos_host_execution_probe.dart';
/// import 'package:rudra_platform_macos/rudra_platform_macos.dart';
///
/// Future<void> main() async {
///   final uid = macos_effective_uid(); // returns: the current process’s effective UID
///
///   final probe = MacOsHostExecutionProbe(uid: uid); // returns: MacOsHostExecutionProbe
///
///   if (await probe.is_owned()) {
///     throw StateError('Host execution is already owned.'); // throws: StateError
///   }
/// }
/// ```
final class MacOsHostExecutionProbe {
  /// Creates an inactive execution probe for [uid].
  ///
  /// [runtime_directory] optionally supplies an isolated native
  /// runtime location.
  const MacOsHostExecutionProbe({required this.uid, this.runtime_directory});

  /// Managed native user identity.
  final int uid;

  /// Optional isolated private runtime directory.
  final String? runtime_directory;

  /// Observes whether the managed host execution lock is retained.
  ///
  /// Returns true when the native lock cannot be exclusively acquired
  /// because another owner retains it.
  ///
  /// Returns false when the validated lock is absent or a temporary
  /// acquisition passes validation and its release completes. Validation
  /// rechecks the runtime directory and compares the opened descriptor
  /// with the lock entry observed before and after acquisition.
  ///
  /// Does not create, unlink or repair host ownership resources.
  ///
  /// Unsafe runtime resources and native failures propagate.
  /// [OwnershipDisposalException] preserves simultaneous validation and
  /// release failures.
  ///
  /// The returned observation cannot exclude a subsequent competing
  /// foreground host acquisition.
  Future<bool> is_owned() async {
    _require_managed_identity();

    final directory =
        runtime_directory ?? MacOsResourceLayout.user_runtime(uid);

    // The private runtime directory controls the host execution
    // lock and must satisfy the existing native security policy.
    final DarwinStatSnapshot previous_directory;
    try {
      previous_directory = await MacOsRuntimeValidation.require_directory(
        path: directory,
        uid: uid,
      );
    } on FileSystemException catch (error) {
      if (error.osError?.errorCode == 2) return false;
      rethrow;
    }

    final path = '$directory/${MacOsResourceLayout.lock_name}';

    final original_lock = MacOsRuntimeValidation.inspect_lock(
      path: path,
      uid: uid,
    );

    // No persistent ownership resource exists at the observed
    // pathname. A read-only probe must not establish one.
    if (original_lock == null) {
      return false;
    }

    final native = DarwinFlock();

    // A persistent lock file alone does not establish active host
    // ownership. Temporary exclusive acquisition distinguishes an
    // inactive lock resource from one retained by another owner.
    final descriptor = native.try_acquire(
      path,
      mode: DarwinLockMode.exclusive,
      file_policy: DarwinLockFilePolicy.existing,
    );

    // Darwin reports lock contention through a null descriptor.
    // Other native acquisition failures propagate as exceptions.
    if (descriptor == null) {
      return true;
    }

    final lease = MacOsHostOwnershipLease(
      native: native,
      descriptor: descriptor,
      path: path,
    );
    await run_with_ownership_rollback(
      lease,
      () => MacOsRuntimeValidation.require_acquired_runtime_lock(
        directory: directory,
        path: path,
        uid: uid,
        descriptor: descriptor,
        previous_directory: previous_directory,
        previous_lock: original_lock,
      ),
    );

    // Release temporary ownership before reporting availability. The
    // managed host must subsequently acquire its own exclusive lease.
    await lease.release();
    return false;
  }

  /// Requires execution under the intended non-root native identity.
  ///
  /// Throws [StateError] when the managed identity is invalid or
  /// differs from the calling process's effective identity.
  ///
  /// Does not attempt native privilege escalation.
  void _require_managed_identity() {
    if (uid <= 0 || macos_effective_uid() != uid) {
      throw StateError('Host execution probing requires the managed user.');
    }
  }
}
