import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';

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
///
/// Example:
/// ```dart
/// final probe = MacOsHostExecutionProbe(uid: uid);
///
/// if (await probe.is_owned()) {
///   throw StateError('Host execution is already owned.');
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
  /// Returns false when the validated lock is absent or temporary
  /// exclusive acquisition succeeds and disposal completes.
  ///
  /// Does not create, unlink or repair host ownership resources.
  ///
  /// Unsafe runtime resources and native failures propagate.
  ///
  /// The returned observation cannot exclude a subsequent competing
  /// foreground host acquisition.
  Future<bool> is_owned() async {
    _require_managed_identity();

    final directory =
        runtime_directory ?? MacOsResourceLayout.user_runtime(uid);

    // The private runtime directory controls the host execution
    // lock and must satisfy the existing native security policy.
    await MacOsRuntimeValidation.require_directory(path: directory, uid: uid);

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

    try {
      _require_unchanged_lock(path: path, original_lock: original_lock);

      return false;
    } finally {
      // Release temporary ownership before reporting availability.
      // The managed host must subsequently acquire this resource
      // through its own exclusive execution ownership provider.
      native.release(descriptor: descriptor, path: path);
    }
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

  /// Confirms that the observed host ownership resource remains present
  /// with its previously established filesystem identity.
  ///
  /// [path] identifies the persistent native ownership resource.
  ///
  /// [original_lock] retains the validated observation obtained before
  /// temporary acquisition.
  ///
  /// The caller must retain temporary exclusive ownership.
  ///
  /// Throws [FileSystemException] when the resource disappears or
  /// its observed filesystem identity changes.
  ///
  /// This is a pathname consistency check, not descriptor-level
  /// filesystem identity verification.
  void _require_unchanged_lock({
    required String path,
    required DarwinStatSnapshot original_lock,
  }) {
    final current_lock = MacOsRuntimeValidation.inspect_lock(
      path: path,
      uid: uid,
    );

    if (current_lock == null) {
      throw FileSystemException(
        'Host ownership resource disappeared during probing.',
        path,
      );
    }

    // Device and inode identifiers together distinguish the previously
    // observed native entry from a replacement filesystem resource.
    final same_entry =
        current_lock.device_id == original_lock.device_id &&
        current_lock.inode == original_lock.inode;

    if (!same_entry) {
      throw FileSystemException(
        'Host ownership resource was replaced during probing.',
        path,
      );
    }
  }
}
