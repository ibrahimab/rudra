import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';

import 'macos_authorized_group.dart';
import 'macos_storage_validation.dart';

/// Resolves and validates the provisioned machine-wide macOS database.
///
/// Example:
/// ```dart
/// import 'package:rudra_host/src/storage/macos/macos_host_storage.dart';
///
/// Future<void> main() async {
///   const storage = MacOsHostStorage(); // returns: MacOsHostStorage
///   final database = await storage.resolve(); // returns: File
///   print(database.path); // prints: the validated database path
/// }
/// ```
final class MacOsHostStorage {
  /// Creates an inactive native storage capability.
  const MacOsHostStorage();

  /// Returns the shared database after verifying its production layout.
  ///
  /// Resolves the recognized Rudra authorization group independently
  /// of existing filesystem ownership.
  ///
  /// Throws [FileSystemException] for missing or unsafe resources,
  /// or when the current user is not authorized.
  ///
  /// Native Directory Services failures propagate.
  /// SQLite creates missing auxiliary files during runtime access.
  Future<File> resolve() async {
    final group = await MacOsAuthorizedGroup.resolve(DarwinDirectoryServices());

    if (group == null) {
      throw const FileSystemException(
        'The Rudra authorization group has not been provisioned.',
        MacOsResourceLayout.data_directory,
      );
    }

    return validate_macos_storage(
      data_directory: MacOsResourceLayout.data_directory,
      administrator_uid: _root_uid,
      authorized_gid: group.gid,
      resolve_groups: _macos_group_ids,
    );
  }

  /// Effective UID of the production provisioning administrator.
  static const _root_uid = 0;

  /// Returns the native directory-service groups of the process user.
  ///
  /// Apple id -G resolves supplemental groups through Directory Services,
  /// including memberships outside the fixed POSIX process group array.
  /// Its underlying group enumeration SPI is private, so use the system tool.
  ///
  /// Native command and numeric identity parsing failures propagate.
  static Future<Set<int>> _macos_group_ids() async {
    final result = await Process.run('/usr/bin/id', ['-G']);

    if (result.exitCode != 0) {
      throw StateError('Unable to resolve macOS group membership.');
    }

    return (result.stdout as String)
        .trim()
        .split(RegExp(r'\s+'))
        .map(int.parse)
        .toSet();
  }
}

/// Validates provisioned shared macOS storage.
///
/// [data_directory] identifies the canonical resource root.
/// [administrator_uid] identifies the required resource owner.
/// [authorized_gid] identifies the independently resolved authorization group.
/// [resolve_groups] supplies the current user's native group memberships.
///
/// Returns the validated database file without opening it.
///
/// Throws [FileSystemException] for missing or unsafe resources.
/// Native membership resolution failures propagate.
///
/// Supply the path of a provisioned data directory and its trusted
/// administrator and authorized group IDs. The injected group resolver
/// represents controlled membership evidence.
///
/// ```dart
/// import 'package:rudra_host/src/storage/macos/macos_host_storage.dart';
///
/// Future<void> main() async {
///   Future<void> validate_storage_fixture(
///     String provisioned_directory,
///     int uid,
///     int gid,
///   ) async {
///     final database = await validate_macos_storage(
///       data_directory: provisioned_directory,
///       administrator_uid: uid,
///       authorized_gid: gid,
///       resolve_groups: () async => {gid},
///     ); // returns: File
///   }
/// }
/// ```
Future<File> validate_macos_storage({
  required String data_directory,
  required int administrator_uid,
  required int authorized_gid,
  required Future<Set<int>> Function() resolve_groups,
}) async {
  final validation = MacOsStorageValidation(
    data_directory: data_directory,
    administrator_uid: administrator_uid,
  );

  if (!await validation.has_data_directory(authorized_gid)) {
    throw FileSystemException(
      'The Rudra data directory has not been provisioned.',
      data_directory,
    );
  }

  if (!(await resolve_groups()).contains(authorized_gid)) {
    throw FileSystemException(
      'The effective user is outside the authorized Rudra group.',
      data_directory,
    );
  }

  if (!await validation.has_runtime_parent(authorized_gid)) {
    throw FileSystemException(
      'The Rudra runtime parent has not been provisioned.',
      validation.runtime_directory,
    );
  }

  if (!await validation.has_database(authorized_gid)) {
    throw FileSystemException(
      'The Rudra database has not been provisioned.',
      validation.database_path,
    );
  }

  return File(validation.database_path);
}
