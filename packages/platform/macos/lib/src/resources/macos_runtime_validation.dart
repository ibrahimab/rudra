import 'dart:io';

import '../filesystem/darwin_lstat.dart';
import '../filesystem/darwin_mode.dart';

/// Validates private macOS runtime resources.
///
/// Host ownership, communication and installation consume the
/// same native filesystem security requirements.
///
/// Run on macOS after provisioning the intended user's runtime directory.
///
/// ```dart
/// import 'package:rudra_platform_macos/rudra_platform_macos.dart';
///
/// Future<void> main() async {
///   final intended_uid = macos_effective_uid();
///   // returns: the current process’s effective UID
///   final runtime_path = MacOsResourceLayout.user_runtime(intended_uid);
///   // returns: the private runtime path for that UID
///
///   final directory = await MacOsRuntimeValidation.require_directory(
///     path: runtime_path,
///     uid: intended_uid,
///   ); // returns: DarwinStatSnapshot
///
///   print(directory.inode); // prints: the verified runtime directory’s inode number
/// }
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
      return _validate_lock(DarwinLStat().inspect_security(path), path, uid);
    } on FileSystemException catch (error) {
      if (error.osError?.errorCode == _entry_missing) {
        return null;
      }

      rethrow;
    }
  }

  /// Revalidates [directory] and the held runtime lock after native open.
  ///
  /// The directory identity must still match [previous_directory]. The
  /// descriptor must match the validated [path] and any [previous_lock].
  /// [uid] is the required owner of both resources. The caller retains the
  /// descriptor and must release it on failure.
  static Future<void> require_acquired_runtime_lock({
    required String directory,
    required String path,
    required int uid,
    required int descriptor,
    required DarwinStatSnapshot previous_directory,
    required DarwinStatSnapshot? previous_lock,
  }) async {
    final current_directory = await require_directory(
      path: directory,
      uid: uid,
    );
    if (!previous_directory.is_same_entry(current_directory)) {
      throw FileSystemException(
        'Rudra runtime directory changed during ownership acquisition.',
        directory,
      );
    }

    require_acquired_lock(
      path: path,
      uid: uid,
      descriptor: descriptor,
      previous: previous_lock,
    );
  }

  /// Validates a held private ownership [descriptor] against [path].
  ///
  /// Both observations must identify the same device and inode, and describe
  /// a regular, singly linked, ACL-free 0600 file owned by [uid].
  /// If [previous] is supplied, it must identify that entry too.
  ///
  /// Throws [FileSystemException] if a read fails, a resource fails the policy
  /// or identities differ. The checks are point-in-time observations.
  /// The caller retains responsibility for descriptor disposal.
  static void require_acquired_lock({
    required String path,
    required int uid,
    required int descriptor,
    required DarwinStatSnapshot? previous,
  }) {
    final current = inspect_lock(path: path, uid: uid);
    if (current == null) {
      throw FileSystemException(
        'Acquired Rudra ownership lock is missing.',
        path,
      );
    }
    if (previous != null && !previous.is_same_entry(current)) {
      throw FileSystemException(
        'Rudra ownership lock changed during acquisition.',
        path,
      );
    }

    // Agreement between pathname reads only establishes what the pathname
    // referred to at those times. Read the descriptor to verify what opened.
    final security = DarwinLStat().inspect_descriptor_security(
      descriptor,
      path: path,
    );
    final opened = _validate_lock(security, path, uid, source: 'opened ');
    if (!opened.is_same_entry(current)) {
      throw FileSystemException(
        'Acquired Rudra ownership descriptor does not match the lock entry.',
        path,
      );
    }
  }

  /// Applies the same private lock policy to pathname and descriptor reads.
  ///
  /// [source] distinguishes failures on opened entries from pathname failures.
  static DarwinStatSnapshot _validate_lock(
    DarwinSecuritySnapshot security,
    String path,
    int uid, {
    String source = '',
  }) {
    final metadata = security.metadata;
    if (security.has_extended_acl ||
        metadata.uid != uid ||
        metadata.type != DarwinFileType.regular_file ||
        metadata.permissions != lock_permissions ||
        metadata.links != 1) {
      throw FileSystemException('Invalid ${source}Rudra ownership lock.', path);
    }
    return metadata;
  }
}
