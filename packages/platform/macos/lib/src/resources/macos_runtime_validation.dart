import 'dart:io';

import '../filesystem/darwin_lstat.dart';
import '../filesystem/darwin_mode.dart';

/// Validates private macOS runtime resources.
///
/// Host ownership, communication and installation consume the
/// same native filesystem security requirements.
///
/// Example:
/// ```dart
/// final directory = await MacOsRuntimeValidation.require_directory(
///   path: runtime_path,
///   uid: intended_uid,
/// );
///
/// print(directory.inode);
/// ```
abstract final class MacOsRuntimeValidation {
  /// POSIX 0700 for private user-owned runtime directories.
  static const directory_permissions =
      DarwinMode.owner_read_write | DarwinMode.owner_execute;

  /// POSIX 0600 for private host ownership locks.
  static const lock_permissions = DarwinMode.owner_read_write;

  /// Darwin ENOENT, identifying an absent filesystem entry.
  static const _entry_missing = 2;

  /// Validates the private runtime directory at [path].
  ///
  /// [uid] identifies its required native owner.
  ///
  /// Returns the validated native filesystem metadata.
  ///
  /// Throws [FileSystemException] for missing resources,
  /// unexpected ownership, permissions, resource types,
  /// symbolic paths or extended ACLs.
  static Future<DarwinStatSnapshot> require_directory({
    required String path,
    required int uid,
  }) async {
    final resource = DarwinLStat().inspect_security(path);
    final metadata = resource.metadata;

    if (resource.has_extended_acl ||
        metadata.uid != uid ||
        metadata.type != DarwinFileType.directory ||
        metadata.permissions != directory_permissions ||
        await Directory(path).resolveSymbolicLinks() != path) {
      throw FileSystemException(
        'Rudra requires a canonical, user-owned '
        '0700 runtime directory.',
        path,
      );
    }

    return metadata;
  }

  /// Inspects an existing host ownership lock at [path].
  ///
  /// [uid] identifies its required native owner.
  ///
  /// Returns validated metadata, or null when the lock is absent.
  ///
  /// Throws [FileSystemException] for unsafe existing resources
  /// or native inspection failures other than ENOENT.
  ///
  /// Does not acquire, create or modify the lock.
  static DarwinStatSnapshot? inspect_lock({
    required String path,
    required int uid,
  }) {
    try {
      final resource = DarwinLStat().inspect_security(path);
      final metadata = resource.metadata;

      if (resource.has_extended_acl ||
          metadata.uid != uid ||
          metadata.type != DarwinFileType.regular_file ||
          metadata.permissions != lock_permissions ||
          metadata.links != 1) {
        throw FileSystemException('Invalid Rudra ownership lock.', path);
      }

      return metadata;
    } on FileSystemException catch (error) {
      if (error.osError?.errorCode == _entry_missing) {
        return null;
      }

      rethrow;
    }
  }
}
