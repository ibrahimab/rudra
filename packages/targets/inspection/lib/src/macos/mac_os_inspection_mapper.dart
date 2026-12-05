import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';

/// Translates Darwin metadata and native failures into portable facts.
///
/// Ordinary inspection and descriptor-relative traversal share
/// the same interpretation of filesystem metadata.
///
/// Supply the native metadata snapshot returned by a successful Darwin path
/// inspection.
///
/// ```dart
/// import 'package:rudra_platform_macos/rudra_platform_macos.dart';
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
/// import 'package:rudra_target_inspection/src/macos/mac_os_inspection_mapper.dart';
///
/// void map_snapshot(DarwinStatSnapshot snapshot) {
///   final entry = MacOsInspectionMapper.entry(
///     TargetPath('/workspace/example.txt'),
///     snapshot,
///   ); // returns: FilesystemEntry
///
///   print(entry.metadata.logical_size_bytes);
///   // prints: the supplied snapshot’s mapped logical size in bytes or null
/// }
/// ```
abstract final class MacOsInspectionMapper {
  /// Darwin allocation accounting uses 512-byte block units.
  static const _allocation_block_bytes = 512;

  /// Maximum representable signed native integer.
  static const _maximum_signed_int64 = 0x7FFFFFFFFFFFFFFF;

  /// Darwin EPERM.
  static const _errno_operation_not_permitted = 1;

  /// Darwin ENOENT.
  static const _errno_not_found = 2;

  /// Darwin EACCES.
  static const _errno_permission_denied = 13;

  /// Darwin ENOTDIR.
  static const _errno_not_directory = 20;

  /// Darwin EINVAL.
  static const _errno_invalid_argument = 22;

  /// Darwin EMFILE.
  static const _errno_process_file_limit = 24;

  /// Darwin ENFILE.
  static const _errno_system_file_limit = 23;

  /// Darwin ELOOP.
  static const _errno_symbolic_link_loop = 62;

  /// Darwin ENAMETOOLONG.
  static const _errno_name_too_long = 63;

  /// Converts [snapshot] into portable facts for [path].
  ///
  /// Unavailable or unrepresentable metadata remains unknown.
  ///
  /// Throws a typed inspection exception when the native
  /// entry type cannot be identified.
  static FilesystemEntry entry(TargetPath path, DarwinStatSnapshot snapshot) {
    return FilesystemEntry(
      path: path,
      kind: _entry_kind(snapshot.type, path),
      metadata: FilesystemMetadata(
        logical_size_bytes: snapshot.logical_size_bytes >= 0
            ? snapshot.logical_size_bytes
            : null,
        allocated_size_bytes: _allocated_size(snapshot),
        identity: _identity(snapshot),
        permissions: FilesystemPermissions(posix_mode: snapshot.permissions),
        modified_at: snapshot.modification_time.to_utc_datetime(),
        accessed_at: snapshot.access_time.to_utc_datetime(),
      ),
    );
  }

  /// Translates a native [error_number] into a portable category.
  ///
  /// Unknown errors remain explicit I/O failures.
  static TargetInspectionErrorCode error_code(int? error_number) {
    return switch (error_number) {
      _errno_not_found => TargetInspectionErrorCode.notFound,
      _errno_operation_not_permitted ||
      _errno_permission_denied => TargetInspectionErrorCode.permissionDenied,
      _errno_not_directory => TargetInspectionErrorCode.notDirectory,
      _errno_invalid_argument ||
      _errno_name_too_long => TargetInspectionErrorCode.invalidPath,
      _errno_symbolic_link_loop => TargetInspectionErrorCode.symbolicLinkLoop,
      _errno_process_file_limit || _errno_system_file_limit =>
        TargetInspectionErrorCode.resourceBudgetExceeded,
      _ => TargetInspectionErrorCode.ioFailure,
    };
  }

  /// Executes a synchronous native [action] with portable error translation.
  ///
  /// [path] and [operation] identify the attempted inspection.
  ///
  /// Existing typed exceptions and unexpected implementation
  /// failures propagate unchanged.
  static T perform<T>(
    TargetPath path,
    TargetInspectionOperation operation,
    T Function() action,
  ) {
    try {
      return action();
    } on ArgumentError catch (error) {
      throw TargetInspectionException(
        code: TargetInspectionErrorCode.invalidPath,
        operation: operation,
        path: path,
        message: 'Invalid native filesystem operation input.',
        cause: error,
      );
    } on FileSystemException catch (error) {
      throw TargetInspectionException(
        code: error_code(error.osError?.errorCode),
        operation: operation,
        path: path,
        message: 'Native filesystem inspection failed.',
        cause: error,
      );
    }
  }

  /// Converts native allocation blocks into bytes.
  ///
  /// Negative and overflowing values remain unknown.
  static int? _allocated_size(DarwinStatSnapshot snapshot) {
    final blocks = snapshot.allocated_blocks;

    if (blocks < 0 ||
        blocks > _maximum_signed_int64 ~/ _allocation_block_bytes) {
      return null;
    }

    return blocks * _allocation_block_bytes;
  }

  /// Converts observed device and inode information into identity.
  ///
  /// An unavailable inode must not become a fabricated identity.
  static FilesystemIdentity? _identity(DarwinStatSnapshot snapshot) {
    if (snapshot.inode <= 0) {
      return null;
    }

    return FilesystemIdentity(
      filesystem_id: 'darwin-dev:${snapshot.device_id}',
      entry_id: snapshot.inode.toString(),
    );
  }

  /// Classifies [type] without resolving symbolic-link destinations.
  ///
  /// An unrecognized native type remains an inspection failure.
  static FilesystemEntryKind _entry_kind(DarwinFileType type, TargetPath path) {
    return switch (type) {
      DarwinFileType.regular_file => FilesystemEntryKind.regularFile,
      DarwinFileType.directory => FilesystemEntryKind.directory,
      DarwinFileType.symbolic_link => FilesystemEntryKind.symbolicLink,
      DarwinFileType.fifo ||
      DarwinFileType.character_device ||
      DarwinFileType.block_device ||
      DarwinFileType.socket ||
      DarwinFileType.whiteout => FilesystemEntryKind.other,
      DarwinFileType.unknown => throw TargetInspectionException(
        code: TargetInspectionErrorCode.ioFailure,
        operation: TargetInspectionOperation.inspect,
        path: path,
        message: 'Unrecognized Darwin filesystem entry type.',
      ),
    };
  }
}
