import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'darwin_mode.dart';

const int _nanoseconds_per_second = 1000000000;
const int _nanoseconds_per_microsecond = 1000;
const int _microseconds_per_second = 1000000;

// Dart DateTime supports dates within 100 million days of
// the Unix epoch, measured in microseconds.
const int _maximum_date_microseconds = 8640000000000000000;

const int _maximum_date_seconds =
    _maximum_date_microseconds ~/ _microseconds_per_second;

/// A native Darwin timestamp relative to the Unix epoch.
///
/// [seconds] is the whole-second component.
/// [nanoseconds] is the fractional component in the range 0 through 999999999.
///
/// The original native precision is preserved in this object.
/// Converting to Dart DateTime loses sub-microsecond precision.
///
/// This observation has native precision and describes a single read.
///
/// Example:
/// ```dart
/// final timestamp = DarwinTimestamp(
///   seconds: 1700000000,
///   nanoseconds: 123456789,
/// );
///
/// final utc = timestamp.to_utc_datetime(); // returns: DateTime or null
/// print(utc?.isUtc); // prints: true
/// ```
final class DarwinTimestamp {
  /// Creates a timestamp from native timespec fields.
  ///
  /// Values are retained unchanged. Invalid or unrepresentable
  /// values are handled by [to_utc_datetime].
  const DarwinTimestamp({required this.seconds, required this.nanoseconds});

  /// Whole seconds since the Unix epoch.
  final int seconds;

  /// Fractional nanoseconds within the native second.
  final int nanoseconds;

  /// Converts the native timestamp to a UTC Dart DateTime.
  ///
  /// Returns null for invalid nanoseconds or timestamps outside
  /// Dart's representable DateTime range.
  ///
  /// Nanoseconds are truncated to microsecond precision.
  /// A timestamp at the Unix epoch is valid and is not treated
  /// as an unknown value.
  ///
  /// The conversion performs no filesystem operations.
  ///
  /// Example:
  /// ```dart
  /// final timestamp = DarwinTimestamp(seconds: 0, nanoseconds: 500000000);
  ///
  /// final utc = timestamp.to_utc_datetime(); // returns: DateTime or null
  /// print(utc?.microsecondsSinceEpoch); // prints: 500000
  /// ```
  DateTime? to_utc_datetime() {
    if (nanoseconds < 0 || nanoseconds >= _nanoseconds_per_second) {
      return null;
    }

    // Check before multiplication to prevent signed integer
    // overflow when handling malformed native observations.
    if (seconds < -_maximum_date_seconds || seconds > _maximum_date_seconds) {
      return null;
    }

    final microseconds =
        seconds * _microseconds_per_second +
        nanoseconds ~/ _nanoseconds_per_microsecond;

    if (microseconds < -_maximum_date_microseconds ||
        microseconds > _maximum_date_microseconds) {
      return null;
    }

    try {
      return DateTime.fromMicrosecondsSinceEpoch(microseconds, isUtc: true);
    } on ArgumentError {
      return null;
    }
  }
}

/// An immutable observation of a Darwin filesystem entry.
///
/// Pathname inspection does not follow a symbolic link in the final path
/// component. Descriptor inspection reports the opened filesystem entry.
///
/// The reported block count describes allocation at inspection time.
///
/// Example:
/// ```dart
/// final metadata = DarwinLStat().inspect('/private/tmp'); // returns: DarwinStatSnapshot
/// print(metadata.uid); // prints: the inspected entry’s numeric owner UID
/// print(metadata.type); // prints: the inspected entry’s Darwin file type
/// ```
final class DarwinStatSnapshot {
  /// Creates a Dart-owned copy of native metadata.
  ///
  /// [mode], [uid], [gid] and [links] preserve resource ownership metadata.
  /// [device_id] and [inode] identify the observed entry. Size, allocation
  /// and timestamps preserve their native units.
  const DarwinStatSnapshot({
    required this.mode,
    required this.uid,
    required this.gid,
    required this.links,
    required this.device_id,
    required this.inode,
    required this.logical_size_bytes,
    required this.allocated_blocks,
    required this.access_time,
    required this.modification_time,
  });

  /// Native POSIX mode including file type and permission bits.
  final int mode;

  /// Effective owner UID recorded on the entry.
  final int uid;

  /// Owner group GID recorded on the entry.
  final int gid;

  /// Native link count, including hard links.
  final int links;

  /// File type decoded independently of permission bits.
  DarwinFileType get type => DarwinFileType.from_mode(mode);

  /// Exact permission and special bits.
  int get permissions => mode & DarwinMode.permission_mask;

  /// Native device identifier, scoped to the inspected host.
  final int device_id;

  /// Native inode identifier for the observed filesystem entry.
  final int inode;

  /// Native apparent size, without recursive aggregation.
  final int logical_size_bytes;

  /// Native allocation count in 512-byte units.
  ///
  /// This is not necessarily the number of blocks exclusively
  /// owned by the entry or recoverable through deletion.
  final int allocated_blocks;

  /// Native time of last access to the entry.
  ///
  /// Some filesystems may suppress or defer access-time updates.
  /// This observation does not prove when a file was last read.
  final DarwinTimestamp access_time;

  /// Native time of last content modification.
  ///
  /// For symbolic links, this describes the link itself.
  /// It does not describe the destination.
  final DarwinTimestamp modification_time;

  /// Whether this observation and [other] report the same device and inode.
  ///
  /// The comparison describes the two observations at inspection time.
  bool is_same_entry(DarwinStatSnapshot other) =>
      device_id == other.device_id && inode == other.inode;
}

/// The 64-bit Darwin representation of a POSIX timespec.
///
/// This type is used solely to preserve the native struct layout.
/// Timestamp conversion is deferred to the metadata implementation.
final class _DarwinTimespec extends Struct {
  /// Whole seconds in the native timespec value.
  @Int64()
  external int tv_sec;

  /// Fractional nanoseconds in the native timespec value.
  @Int64()
  external int tv_nsec;
}

/// Darwin's 64-bit `struct stat` representation.
///
/// Field ordering and widths follow Apple's `sys/stat.h`.
///
/// This layout targets 64-bit macOS processes on supported Darwin
/// architectures. It must be validated against native fixtures
/// before being relied upon for production inspection.
///
/// Never use this structure for Linux or Windows.
final class _DarwinStat extends Struct {
  /// Device identifier owning the filesystem entry.
  @Int32()
  external int st_dev;

  /// POSIX file-type and permission mode bits.
  @Uint16()
  external int st_mode;

  /// Number of native hard links to the entry.
  @Uint16()
  external int st_nlink;

  /// Filesystem inode identity within [st_dev].
  @Uint64()
  external int st_ino;

  /// Native numeric owner user identifier.
  @Uint32()
  external int st_uid;

  /// Native numeric owner group identifier.
  @Uint32()
  external int st_gid;

  /// Device identifier associated with a device entry.
  @Int32()
  external int st_rdev;

  /// Native last-access timestamp.
  external _DarwinTimespec st_atimespec;

  /// Native last-content-modification timestamp.
  external _DarwinTimespec st_mtimespec;

  /// Native last-metadata-change timestamp.
  external _DarwinTimespec st_ctimespec;

  /// Native filesystem-entry creation timestamp.
  external _DarwinTimespec st_birthtimespec;

  /// Apparent filesystem-entry size in bytes.
  @Int64()
  external int st_size;

  /// Number of allocated native 512-byte blocks.
  @Int64()
  external int st_blocks;

  /// Filesystem-preferred block size for I/O.
  @Int32()
  external int st_blksize;

  /// Native file flags reported by Darwin.
  @Uint32()
  external int st_flags;

  /// Native generation number associated with the entry.
  @Uint32()
  external int st_gen;

  /// Reserved signed field retained for native ABI layout.
  @Int32()
  external int st_lspare;

  /// Reserved native 64-bit fields retained for ABI layout.
  @Array(2)
  external Array<Int64> st_qspare;
}

/// C ABI for lstat inspection without following the final symbolic link.
typedef _LstatNative = Int32 Function(Pointer<Utf8>, Pointer<_DarwinStat>);

/// Dart FFI mapping for native lstat inspection.
typedef _LstatDart = int Function(Pointer<Utf8>, Pointer<_DarwinStat>);

/// C ABI for retrieving the native errno location.
typedef _ErrnoNative = Pointer<Int32> Function();

/// Dart FFI mapping for reading the native errno location.
typedef _ErrnoDart = Pointer<Int32> Function();

/// Filesystem metadata and extended ACL presence from the same native read.
///
/// A native lock check can compare regular-file type, link count, ownership,
/// permissions and ACL presence from the returned snapshot.
typedef DarwinSecuritySnapshot = ({
  DarwinStatSnapshot metadata,
  bool has_extended_acl,
});

/// Native C ABI for descriptor metadata inspection.
typedef _FstatNative = Int32 Function(Int32, Pointer<_DarwinStat>);

/// Dart representation of descriptor metadata inspection.
typedef _FstatDart = int Function(int, Pointer<_DarwinStat>);

/// Native C ABI for descriptor-relative metadata inspection.
typedef _FstatAtNative = Int32 Function(
  Int32,
  Pointer<Utf8>,
  Pointer<_DarwinStat>,
  Int32,
);

/// Dart representation of descriptor-relative metadata inspection.
typedef _FstatAtDart = int Function(
  int,
  Pointer<Utf8>,
  Pointer<_DarwinStat>,
  int,
);

/// Provides read-only native filesystem inspection on macOS.
///
/// Pathname reads preserve the identity and type of symbolic links in the
/// final component. Descriptor reads inspect the opened entry directly.
///
/// A successful call returns a Dart-owned snapshot. Native memory
/// is freed before the method returns.
///
/// Errors are preserved as [FileSystemException] with their native
/// [OSError] codes for the owning capability to interpret.
///
/// Limitations:
/// - Requires a 64-bit macOS Dart VM.
/// - Calls native functions synchronously.
/// - Intermediate symbolic links may still be traversed.
/// - Does not establish containment inside a session root.
/// - Does not provide race-safe authorization for future deletion.
/// - Rejects trailing separators other than the root path to avoid
///   unintentionally following a final symbolic link.
///
/// Example:
/// ```dart
/// final native = DarwinLStat();
/// final result = native.inspect('/tmp/example.txt'); // returns: DarwinStatSnapshot
///
/// print(result.logical_size_bytes); // prints: the fixture file’s logical size in bytes
/// ```
final class DarwinLStat {
  /// Initializes the Darwin native function bindings.
  ///
  /// Throws [UnsupportedError] outside macOS.
  ///
  /// Resolves the regular metadata and errno bindings at construction.
  /// The extended metadata bindings resolve on first use. A failed
  /// symbol lookup propagates to the caller.
  DarwinLStat() {
    if (!Platform.isMacOS) {
      throw UnsupportedError('DarwinLStat requires macOS.');
    }

    final library = DynamicLibrary.process();

    _lstat = _lookup_lstat(library);
    _errno = library.lookupFunction<_ErrnoNative, _ErrnoDart>('__error');
  }

  /// Native metadata inspection without following the final link.
  late final _LstatDart _lstat;

  /// Extended metadata inspection with the same no-follow behavior.
  late final _LstatExtendedDart _lstat_extended = _lookup_lstat_extended();

  /// Extended metadata inspection of an open descriptor.
  late final _FstatExtendedDart _fstat_extended = _lookup_fstat_extended();

  /// Native thread-local errno accessor.
  late final _ErrnoDart _errno;

  /// Native metadata inspection of an established descriptor.
  late final _FstatDart _fstat = DynamicLibrary.process()
      .lookupFunction<_FstatNative, _FstatDart>(_inode64_symbol('fstat'));

  /// Native metadata inspection relative to a directory descriptor.
  late final _FstatAtDart _fstatat = DynamicLibrary.process()
      .lookupFunction<_FstatAtNative, _FstatAtDart>(_inode64_symbol('fstatat'));

  /// Darwin AT_SYMLINK_NOFOLLOW from sys/fcntl.h.
  static const _at_symbolic_link_no_follow = 0x0020;

  /// Darwin AT_FDCWD. The absolute path does not use a working directory.
  static const _at_current_directory = -2;

  /// Darwin AT_SYMLINK_NOFOLLOW_ANY from sys/fcntl.h.
  static const _at_symbolic_link_no_follow_any = 0x0800;

  /// Reads [path] without following any symbolic link.
  ///
  /// The final link is observed as an entry. Intermediate links fail.
  /// Throws [ArgumentError] for invalid paths and [FileSystemException]
  /// when verification cannot be established. This is read-only.
  ///
  /// Example:
  /// ```dart
  /// final facts = DarwinLStat().inspect_without_following_links('/private/tmp');
  /// print(facts.type); // prints: the inspected entry kind
  /// ```
  DarwinStatSnapshot inspect_without_following_links(String path) =>
      _inspect_path(
        path,
        'fstatat',
        (native_path, stat) => _fstatat(
          _at_current_directory,
          native_path,
          stat,
          _at_symbolic_link_no_follow | _at_symbolic_link_no_follow_any,
        ),
      );

  /// Inspects one filesystem entry without following its final link.
  ///
  /// [path] must be an absolute macOS path without a NUL character.
  /// A trailing slash is rejected except for `/`.
  ///
  /// Throws [ArgumentError] for invalid input.
  ///
  /// Throws [FileSystemException] if native `lstat` fails. The
  /// original native errno is retained in the exception's OSError.
  ///
  /// This operation performs no filesystem modification.
  ///
  /// Example:
  /// ```dart
  /// final result = DarwinLStat().inspect('/tmp'); // returns: DarwinStatSnapshot
  ///
  /// print(result.inode); // prints: the inspected entry’s native inode number
  /// ```
  DarwinStatSnapshot inspect(String path) =>
      _inspect_path(path, 'lstat', _lstat);

  /// Inspects the filesystem object referenced by [descriptor].
  ///
  /// [path] supplies diagnostic context only.
  ///
  /// Returns a Dart-owned metadata snapshot that may outlive
  /// the descriptor.
  ///
  /// The caller retains descriptor ownership and must keep it
  /// open throughout inspection.
  ///
  /// Throws [FileSystemException] when native inspection fails.
  ///
  /// `descriptor` is an open native macOS file descriptor for the entry being
  /// inspected. Its owner keeps it open during inspection.
  ///
  /// Example:
  /// ```dart
  /// final native = DarwinLStat();
  /// final snapshot = native.inspect_descriptor(descriptor, path: '/workspace');
  /// // returns: DarwinStatSnapshot
  ///
  /// print(snapshot.inode);
  /// // prints: the inode number observed through the supplied descriptor
  /// ```
  DarwinStatSnapshot inspect_descriptor(
    int descriptor, {
    required String path,
  }) {
    return _inspect_stat(path, 'fstat', (stat) => _fstat(descriptor, stat));
  }

  /// Inspects one immediate child relative to [descriptor].
  ///
  /// [name] must identify exactly one filesystem component.
  /// [path] supplies diagnostic context and is not resolved.
  ///
  /// The final symbolic-link component is never followed.
  ///
  /// Throws [ArgumentError] for invalid descriptor-relative
  /// input and [FileSystemException] for native failures.
  ///
  /// The caller retains ownership of the supplied descriptor.
  ///
  /// `descriptor` is an open native descriptor for the parent directory. The
  /// child name is relative to that directory.
  ///
  /// Example:
  /// ```dart
  /// final native = DarwinLStat();
  /// final snapshot = native.inspect_relative(
  ///   descriptor,
  ///   'example.txt',
  ///   path: '/workspace/example.txt',
  /// ); // returns: DarwinStatSnapshot
  /// ```
  DarwinStatSnapshot inspect_relative(
    int descriptor,
    String name, {
    required String path,
  }) {
    _validate_relative_input(descriptor, name);

    final native_name = name.toNativeUtf8(allocator: calloc);

    try {
      return _inspect_stat(
        path,
        'fstatat',
        (stat) => _fstatat(
          descriptor,
          native_name,
          stat,
          _at_symbolic_link_no_follow,
        ),
      );
    } finally {
      calloc.free(native_name);
    }
  }

  /// Validates one descriptor-relative filesystem component.
  ///
  /// Negative descriptors are rejected to prevent accidentally
  /// using Darwin's process-relative AT_FDCWD descriptor.
  static void _validate_relative_input(int descriptor, String name) {
    if (descriptor < 0 ||
        name.isEmpty ||
        name == '.' ||
        name == '..' ||
        name.contains('/') ||
        name.contains('\u0000')) {
      throw ArgumentError(
        'Expected an open descriptor and one child component.',
      );
    }
  }

  /// Resolves the required 64-bit inode symbol for [operation].
  ///
  /// Intel macOS uses the explicitly versioned inode ABI.
  /// ARM64 macOS uses the native unsuffixed ABI.
  ///
  /// Unsupported ABIs fail without falling back to an
  /// incompatible native stat structure.
  static String _inode64_symbol(String operation) {
    return switch (Abi.current()) {
      Abi.macosArm64 => operation,
      Abi.macosX64 => '$operation\$INODE64',
      _ => throw UnsupportedError('Unsupported macOS inode ABI.'),
    };
  }

  /// Inspects [path] and checks for an extended ACL in the same native read.
  ///
  /// Accepts the same absolute path syntax as [inspect]. Returns a snapshot
  /// together with the presence of an ACL. Throws [FileSystemException] when
  /// either metadata or ACL presence cannot be read.
  DarwinSecuritySnapshot inspect_security(String path) => _inspect_security(
    path,
    (security) => _inspect_path(
      path,
      'lstatx_np',
      (native_path, stat) => _lstat_extended(native_path, stat, security),
    ),
  );

  /// Inspects the entry referenced by an open [descriptor] using `fstatx_np`.
  ///
  /// [path] is used for diagnostics only. The caller retains responsibility
  /// for the descriptor and must keep it open throughout the read.
  /// Throws [FileSystemException] when metadata or ACL presence is unavailable.
  /// The returned snapshot belongs to Dart and can outlive the descriptor.
  ///
  /// `descriptor` is the open native lock descriptor and `lock_path` its
  /// diagnostic pathname. The caller retains the descriptor.
  ///
  /// Example:
  /// ```dart
  /// final security = DarwinLStat().inspect_descriptor_security(
  ///   descriptor,
  ///   path: lock_path,
  /// ); // returns: ({bool has_extended_acl, DarwinStatSnapshot metadata})
  /// print(security.metadata.inode); // prints: the inode number of the inspected lock
  /// ```
  DarwinSecuritySnapshot inspect_descriptor_security(
    int descriptor, {
    required String path,
  }) => _inspect_security(
    path,
    (security) => _inspect_stat(
      path,
      'fstatx_np',
      (stat) => _fstat_extended(descriptor, stat, security),
    ),
  );

  /// Uses [read_stat] to populate an owned native file security result.
  ///
  /// Queries ACL presence from that result and frees it before returning.
  /// [path] labels native failures for both pathname and descriptor reads.
  DarwinSecuritySnapshot _inspect_security(
    String path,
    DarwinStatSnapshot Function(Pointer<Void>) read_stat,
  ) {
    final security = _filesec_init();
    if (security == nullptr) {
      throw _native_error('filesec_init', path);
    }
    try {
      final metadata = read_stat(security);
      final has_acl = calloc<Int>();
      try {
        // Query property presence on the existing filesec_t. This keeps
        // ACL evidence tied to the entry inspected by the stat call.
        if (_filesec_query(security, _filesec_acl, has_acl) != 0) {
          throw _native_error('filesec_query_property', path);
        }
        return (metadata: metadata, has_extended_acl: has_acl.value != 0);
      } finally {
        calloc.free(has_acl);
      }
    } finally {
      _filesec_free(security);
    }
  }

  /// Validates and encodes a native [path] before reading its metadata.
  DarwinStatSnapshot _inspect_path(
    String path,
    String operation,
    _LstatDart read_stat,
  ) {
    if (path.isEmpty ||
        !path.startsWith('/') ||
        path.contains('\u0000') ||
        (path.length > 1 && path.endsWith('/'))) {
      throw ArgumentError.value(
        path,
        'path',
        'Expected an absolute macOS path without NUL or a trailing slash.',
      );
    }

    final native_path = path.toNativeUtf8(allocator: calloc);
    try {
      return _inspect_stat(
        path,
        operation,
        (stat) => read_stat(native_path, stat),
      );
    } finally {
      calloc.free(native_path);
    }
  }

  /// Copies the native metadata returned by [read_stat] into Dart values.
  ///
  /// [operation] names the failed native call in error diagnostics.
  DarwinStatSnapshot _inspect_stat(
    String path,
    String operation,
    int Function(Pointer<_DarwinStat>) read_stat,
  ) {
    final native_stat = calloc<_DarwinStat>();
    try {
      if (read_stat(native_stat) != 0) {
        throw _native_error(operation, path);
      }

      final stat = native_stat.ref;

      return DarwinStatSnapshot(
        mode: stat.st_mode,
        uid: stat.st_uid,
        gid: stat.st_gid,
        links: stat.st_nlink,
        device_id: stat.st_dev,
        inode: stat.st_ino,
        logical_size_bytes: stat.st_size,
        allocated_blocks: stat.st_blocks,
        access_time: DarwinTimestamp(
          seconds: stat.st_atimespec.tv_sec,
          nanoseconds: stat.st_atimespec.tv_nsec,
        ),
        modification_time: DarwinTimestamp(
          seconds: stat.st_mtimespec.tv_sec,
          nanoseconds: stat.st_mtimespec.tv_nsec,
        ),
      );
    } finally {
      calloc.free(native_stat);
    }
  }

  /// Captures the native error immediately after a failed [operation].
  FileSystemException _native_error(String operation, String path) {
    final error_number = _errno().value;
    return FileSystemException(
      'Native filesystem metadata unavailable.',
      path,
      OSError(operation, error_number),
    );
  }

  /// Resolves the Darwin native `lstat` symbol.
  ///
  /// The 64-bit inode variant is preferred. Modern macOS toolchains
  /// may also expose the unsuffixed symbol.
  ///
  /// Both variants must be validated against the expected 64-bit
  /// struct layout by the native integration tests.
  static _LstatDart _lookup_lstat(DynamicLibrary library) {
    try {
      return library.lookupFunction<_LstatNative, _LstatDart>('lstat\$INODE64');
    } on ArgumentError {
      return library.lookupFunction<_LstatNative, _LstatDart>('lstat');
    }
  }
}

/// C ABI for Darwin metadata with an extended file security result.
typedef _LstatExtendedNative = Int Function(
  Pointer<Utf8>,
  Pointer<_DarwinStat>,
  Pointer<Void>,
);

/// Dart binding for extended no-follow metadata.
typedef _LstatExtendedDart = int Function(
  Pointer<Utf8>,
  Pointer<_DarwinStat>,
  Pointer<Void>,
);

/// Resolves the 64-bit inode variant of Darwin's extended stat.
_LstatExtendedDart _lookup_lstat_extended() {
  final library = DynamicLibrary.process();
  try {
    return library.lookupFunction<_LstatExtendedNative, _LstatExtendedDart>(
      'lstatx_np\$INODE64',
    );
  } on ArgumentError {
    return library.lookupFunction<_LstatExtendedNative, _LstatExtendedDart>(
      'lstatx_np',
    );
  }
}

/// C ABI for `fstatx_np(int, struct stat *, filesec_t)` from `sys/stat.h`.
///
/// The opaque `filesec_t` is allocated by `filesec_init` before the call.
typedef _FstatExtendedNative = Int Function(
  Int,
  Pointer<_DarwinStat>,
  Pointer<Void>,
);

/// Dart binding for extended descriptor metadata.
typedef _FstatExtendedDart = int Function(
  int,
  Pointer<_DarwinStat>,
  Pointer<Void>,
);

/// Resolves the extended stat symbol for the 64-bit inode layout.
///
/// The arm64 SDK exports `fstatx_np`. The suffixed `fstatx_np$INODE64`
/// symbol provides the 64-bit inode ABI on x86_64.
_FstatExtendedDart _lookup_fstat_extended() {
  final library = DynamicLibrary.process();
  try {
    return library.lookupFunction<_FstatExtendedNative, _FstatExtendedDart>(
      'fstatx_np\$INODE64',
    );
  } on ArgumentError {
    return library.lookupFunction<_FstatExtendedNative, _FstatExtendedDart>(
      'fstatx_np',
    );
  }
}

/// Darwin FILESEC_ACL property selector.
const _filesec_acl = 5;

/// Allocates a native file security result.
final _filesec_init = DynamicLibrary.process()
    .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
      'filesec_init',
    );

/// Disposes a native file security result and its owned data.
final _filesec_free = DynamicLibrary.process()
    .lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>(
      'filesec_free',
    );

/// Queries whether the file security result contains a property.
final _filesec_query = DynamicLibrary.process()
    .lookupFunction<
      Int Function(Pointer<Void>, Int, Pointer<Int>),
      int Function(Pointer<Void>, int, Pointer<Int>)
    >('filesec_query_property');
