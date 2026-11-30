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
  /// Returns true on exclusive lock contention and false when the
  /// validated lock is absent or can be temporarily acquired.
  ///
  /// Does not create, unlink or repair host ownership resources.
  ///
  /// Unsafe runtime resources and native failures propagate.
  ///
  /// The returned observation cannot exclude a subsequent competing
  /// foreground host acquisition.
  Future<bool> is_owned() async {
    if (uid <= 0 || macos_effective_uid() != uid) {
      throw StateError('Host execution probing requires the managed user.');
    }

    final directory =
        runtime_directory ?? MacOsResourceLayout.user_runtime(uid);

    await MacOsRuntimeValidation.require_directory(path: directory, uid: uid);

    final path = '$directory/${MacOsResourceLayout.lock_name}';

    final before = MacOsRuntimeValidation.inspect_lock(path: path, uid: uid);

    if (before == null) {
      return false;
    }

    final native = DarwinFlock();

    final descriptor = native.try_acquire(
      path,
      mode: DarwinLockMode.exclusive,
      file_policy: DarwinLockFilePolicy.existing,
    );

    if (descriptor == null) {
      return true;
    }

    try {
      final current = MacOsRuntimeValidation.inspect_lock(path: path, uid: uid);

      if (current == null ||
          current.device_id != before.device_id ||
          current.inode != before.inode) {
        throw FileSystemException(
          'Host ownership resource changed during probing.',
          path,
        );
      }

      return false;
    } finally {
      // The service manager must never retain host execution
      // ownership while requesting native process activation.
      native.release(descriptor: descriptor, path: path);
    }
  }
}
