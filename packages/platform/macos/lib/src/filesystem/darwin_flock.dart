import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'darwin_mode.dart';

/// Opens an existing file descriptor for read-only access.
const int _o_rdonly = 0x0000;

/// Opens a native file descriptor for reading and writing.
const int _o_rdwr = 0x0002;

/// Rejects lock contention without blocking the calling process.
const int _o_nonblock = 0x0004;

/// Acquires a shared lock atomically during file opening.
const int _o_shlock = 0x0010;

/// Acquires an exclusive lock atomically during file opening.
const int _o_exlock = 0x0020;

/// Rejects symbolic links in the final path component.
const int _o_nofollow = 0x0100;

/// Creates the lock file when it does not already exist.
const int _o_creat = 0x0200;

/// Requires exclusive file creation when combined with [_o_creat].
///
/// Fails when the designated filesystem entry already exists.
const int _o_excl = 0x0800;

/// Prevents descriptor inheritance across process execution.
const int _o_cloexec = 0x01000000;

/// Darwin EWOULDBLOCK error number.
///
/// Indicates that a nonblocking lock acquisition could not
/// proceed because of incompatible existing ownership.
const int _e_would_block = 35;

/// Native C ABI for Darwin's `open` function.
///
/// Accepts a native pathname, opening flags and a variadic
/// file creation mode. Returns a native file descriptor
/// on success or -1 on failure.
typedef _OpenNative = Int Function(Pointer<Utf8>, Int, VarArgs<(Int,)>);

/// Dart mapping of Darwin's native `open` function.
///
/// Represents the pathname as a native UTF-8 pointer and
/// the opening flags, creation mode and returned descriptor
/// as Dart integers.
typedef _OpenDart = int Function(Pointer<Utf8>, int, int);

/// Native C ABI for Darwin's `close` function.
///
/// Accepts an acquired file descriptor. Returns zero on
/// successful closure or -1 on failure.
typedef _CloseNative = Int Function(Int);

/// Dart mapping of Darwin's native `close` function.
///
/// Accepts a native descriptor and returns its disposal status
/// as a Dart integer.
typedef _CloseDart = int Function(int);

/// Native C ABI for Darwin's `__error` function.
///
/// Returns a pointer to the calling thread's native errno value.
/// The referenced memory is owned by the operating system.
typedef _ErrnoNative = Pointer<Int32> Function();

/// Dart mapping of Darwin's native `__error` function.
///
/// Returns a borrowed pointer to the calling thread's errno
/// value. The caller must not free the referenced memory.
typedef _ErrnoDart = Pointer<Int32> Function();

/// Determines the concurrency permitted by a native file lock.
///
/// Example
///
/// A host can hold shared machine coordination while running. An installer
/// needs exclusive access before changing the coordinated resources.
enum DarwinLockMode {
  /// Permits concurrent shared holders but excludes exclusive holders.
  shared,

  /// Excludes both shared and exclusive holders.
  exclusive,
}

/// Determines whether lock acquisition may create a filesystem entry.
///
/// Example
///
/// Use existing when only opening an already provisioned lock is allowed. Use
/// create_new when publishing a fresh file requires exclusive creation.
enum DarwinLockFilePolicy {
  /// Requires an existing lock file without creating one.
  existing,

  /// Creates the lock file when it does not already exist.
  create_if_missing,

  /// Requires creation of a new file and rejects existing entries.
  create_new,
}

/// Provides kernel-managed shared and exclusive Darwin file locking.
///
/// Acquires a lock atomically while opening its associated file.
/// The acquired descriptor retains ownership until closed or until
/// the owning process terminates.
///
/// Callers remain responsible for validating the resource location,
/// ownership, permissions and filesystem type before acquisition.
/// A caller that needs to establish the acquired entry's identity must
/// compare metadata from the open descriptor and the validated pathname.
///
/// Example:
/// ```dart
/// import 'package:rudra_platform_macos/rudra_platform_macos.dart';
///
/// void main() {
///   final native = DarwinFlock(); // returns: DarwinFlock
///   final descriptor = native.try_acquire(
///     '/workspace/rudra/rudra.lock',
///     mode: DarwinLockMode.exclusive,
///     file_policy: DarwinLockFilePolicy.create_if_missing,
///   ); // returns: an owned native descriptor, or null when the lock is busy
///
///   if (descriptor != null) {
///     native.release(descriptor: descriptor, path: '/workspace/rudra/rudra.lock');
///   }
/// }
/// ```
final class DarwinFlock {
  /// Initializes the native Darwin locking bindings.
  ///
  /// Throws [UnsupportedError] outside macOS.
  /// Native symbol-resolution failures propagate.
  DarwinFlock() {
    if (!Platform.isMacOS) {
      throw UnsupportedError('DarwinFlock requires macOS.');
    }

    final library = DynamicLibrary.process();

    _open = library.lookupFunction<_OpenNative, _OpenDart>('open');
    _close = library.lookupFunction<_CloseNative, _CloseDart>('close');

    _errno = library.lookupFunction<_ErrnoNative, _ErrnoDart>('__error');
  }

  /// Native file opening and atomic lock acquisition.
  late final _OpenDart _open;

  /// Native descriptor disposal.
  late final _CloseDart _close;

  /// Binds Darwin's `fchmod`, whose `mode_t` argument is a `uint16_t`.
  late final _fchmod = DynamicLibrary.process()
      .lookupFunction<Int Function(Int, Uint16), int Function(int, int)>(
        'fchmod',
      );

  /// Native thread-local error retrieval.
  late final _ErrnoDart _errno;

  /// Attempts nonblocking acquisition of a native lock at [path].
  ///
  /// [path] must be absolute and must not contain NUL characters.
  /// [mode] determines the requested concurrency.
  /// [file_policy] determines whether file creation is permitted.
  ///
  /// Shared acquisition requires an existing file and opens it read-only.
  /// [read_only] allows an exclusive probe without write access to an
  /// existing file. Use it to verify release of existing ownership without
  /// requiring write access to an administrator-owned coordination file.
  ///
  /// Newly created files request owner-only read and write permissions,
  /// subject to the process umask.
  ///
  /// Returns an acquired descriptor, or null on lock contention.
  ///
  /// Throws [ArgumentError] for invalid paths or incompatible options,
  /// and [FileSystemException] for other native failures.
  ///
  /// The caller assumes responsibility for descriptor disposal through
  /// [release].
  int? try_acquire(
    String path, {
    required DarwinLockMode mode,
    DarwinLockFilePolicy file_policy = DarwinLockFilePolicy.existing,
    bool read_only = false,
  }) {
    if (!path.startsWith('/') || path.contains('\u0000')) {
      throw ArgumentError.value(
        path,
        'path',
        'Expected an absolute native lock path.',
      );
    }

    if ((mode == DarwinLockMode.shared || read_only) &&
        file_policy != DarwinLockFilePolicy.existing) {
      throw ArgumentError.value(
        file_policy,
        'file_policy',
        'Read-only ownership requires an existing lock file.',
      );
    }

    final access_flags = switch (mode) {
      DarwinLockMode.shared => _o_rdonly | _o_shlock,
      DarwinLockMode.exclusive => (read_only ? _o_rdonly : _o_rdwr) | _o_exlock,
    };

    final creation_flags = switch (file_policy) {
      DarwinLockFilePolicy.existing => 0,
      DarwinLockFilePolicy.create_if_missing => _o_creat,
      DarwinLockFilePolicy.create_new => _o_creat | _o_excl,
    };

    final native_path = path.toNativeUtf8(allocator: calloc);

    try {
      // Acquire ownership atomically during open. Prevent symbolic
      // link traversal at the final component and descriptor
      // inheritance across subsequent process execution.
      final descriptor = _open(
        native_path,
        access_flags | creation_flags | _o_nonblock | _o_nofollow | _o_cloexec,
        DarwinMode.owner_read_write,
      );

      if (descriptor >= 0) {
        return descriptor;
      }

      // Capture errno before another native operation can replace it.
      final error_number = _errno().value;

      if (error_number == _e_would_block) {
        return null;
      }

      throw FileSystemException(
        'Unable to acquire native file ownership.',
        path,
        OSError('open', error_number),
      );
    } finally {
      calloc.free(native_path);
    }
  }

  /// Sets [permissions] on the entry referenced by [descriptor].
  ///
  /// [path] is used for diagnostics only. The caller must own the descriptor
  /// and authorize the permission change before calling this method.
  ///
  /// Throws [FileSystemException] with the native errno on failure.
  /// Descriptor ownership remains with the caller.
  void set_permissions({
    required int descriptor,
    required String path,
    required int permissions,
  }) {
    if (_fchmod(descriptor, permissions) != 0) {
      final error_number = _errno().value;
      throw FileSystemException(
        'Unable to establish native lock permissions.',
        path,
        OSError('fchmod', error_number),
      );
    }
  }

  /// Releases the acquired native [descriptor].
  ///
  /// [path] identifies the associated lock file for diagnostics.
  ///
  /// Throws [FileSystemException] if native descriptor disposal fails.
  /// The lock file remains available for subsequent acquisitions.
  void release({required int descriptor, required String path}) {
    // Closing the descriptor releases its associated kernel lock
    // without unlinking the underlying filesystem entry.
    if (_close(descriptor) != 0) {
      final error_number = _errno().value;

      throw FileSystemException(
        'Unable to release native file ownership.',
        path,
        OSError('close', error_number),
      );
    }
  }
}
