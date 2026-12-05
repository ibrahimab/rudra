import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';

/// Defines and validates the native shared Rudra storage resources.
///
/// Installation and host startup consume the same ownership,
/// resource-type and permission requirements.
///
/// Construction performs no native inspection.
///
/// Resolve the installed Rudra authorized group on macOS before checking the
/// production database path.
///
/// ```dart
/// import 'package:rudra_host/src/storage/macos/macos_storage_validation.dart';
///
/// Future<void> main() async {
///   Future<void> check_database(int authorized_gid) async {
///     const validation = MacOsStorageValidation(); // returns: MacOsStorageValidation
///
///     if (await validation.has_database(authorized_gid)) {
///       print(validation.database_path);
///       // prints: the configured database path when validation succeeds
///     }
///   }
/// }
/// ```
final class MacOsStorageValidation {
  /// Configures shared storage validation.
  ///
  /// [data_directory] identifies the absolute native resource root.
  /// [administrator_uid] identifies the required resource owner.
  ///
  /// Production uses the defaults. Alternative values support
  /// trusted isolated composition and native integration tests.
  const MacOsStorageValidation({
    this.data_directory = MacOsResourceLayout.data_directory,
    this.administrator_uid = 0,
  });

  /// Absolute shared storage directory.
  final String data_directory;

  /// Required owner of administrator-managed resources.
  final int administrator_uid;

  /// POSIX 0750 for the protected runtime parent.
  static const runtime_permissions =
      DarwinMode.owner_read_write |
      DarwinMode.owner_execute |
      DarwinMode.group_read |
      DarwinMode.group_execute;

  /// POSIX 1770 for administrator-owned shared storage.
  ///
  /// The sticky bit protects administrator-owned entries from
  /// removal or replacement by authorized group members.
  static const data_permissions =
      runtime_permissions | DarwinMode.group_write | DarwinMode.sticky;

  /// POSIX 0660 for shared SQLite database resources.
  static const database_permissions =
      DarwinMode.owner_read_write |
      DarwinMode.group_read |
      DarwinMode.group_write;

  /// Darwin ENOENT, indicating a missing filesystem entry.
  static const _entry_missing = 2;

  /// Permission bits allowing non-owner directory modification.
  static const _non_owner_write =
      DarwinMode.group_write | DarwinMode.other_write;

  /// Absolute shared runtime parent location.
  String get runtime_directory =>
      '$data_directory/${MacOsResourceLayout.runtime_name}';

  /// Absolute shared SQLite database location.
  String get database_path =>
      '$data_directory/${MacOsResourceLayout.database_name}';

  /// Inspects the native resource at [path] without following its
  /// final symbolic link.
  ///
  /// Returns null only when native inspection reports ENOENT.
  ///
  /// Permission failures, unavailable metadata and other native
  /// errors propagate rather than being interpreted as absence.
  static ({DarwinStatSnapshot metadata, bool has_extended_acl})? inspect_entry(
    String path,
  ) {
    try {
      return DarwinLStat().inspect_security(path);
    } on FileSystemException catch (error) {
      if (error.osError?.errorCode == _entry_missing) {
        return null;
      }

      rethrow;
    }
  }

  /// Validates the administrator-controlled storage ancestor boundary.
  ///
  /// Production validates every ancestor of the fixed native data path.
  /// Isolated composition must supply a trusted fixture parent.
  ///
  /// Rejects symbolic paths, extended ACLs and directory permissions
  /// allowing modification by non-owners.
  ///
  /// Throws [ArgumentError] for invalid paths and [FileSystemException]
  /// for missing, unsafe or unverifiable ancestors.
  ///
  /// Never changes ancestor ownership or permissions.
  Future<void> validate_ancestor_boundary() async {
    if (!data_directory.startsWith('/') || data_directory.contains('\u0000')) {
      throw ArgumentError.value(
        data_directory,
        'data_directory',
        'Expected an absolute native storage path.',
      );
    }

    var parent = Directory(data_directory).parent;

    final production = data_directory == MacOsResourceLayout.data_directory;

    while (true) {
      final resource = inspect_entry(parent.path);

      if (resource == null ||
          resource.has_extended_acl ||
          resource.metadata.uid != administrator_uid ||
          resource.metadata.type != DarwinFileType.directory ||
          (resource.metadata.permissions & _non_owner_write) != 0 ||
          await parent.resolveSymbolicLinks() != parent.path) {
        throw FileSystemException(
          'Rudra requires a protected administrator-owned '
          'storage ancestor.',
          parent.path,
        );
      }

      if (!production || parent.parent.path == parent.path) {
        break;
      }

      parent = parent.parent;
    }
  }

  /// Checks whether the shared data directory is established.
  ///
  /// [authorized_gid] identifies the recognized Rudra group.
  ///
  /// Returns false when the directory is absent.
  ///
  /// An absent group is permitted only while the directory is
  /// also absent. Existing resources require verified authorization.
  ///
  /// Throws [FileSystemException] for unsafe or incompatible resources.
  Future<bool> has_data_directory(int? authorized_gid) async {
    final resource = inspect_entry(data_directory);

    if (resource == null) {
      return false;
    }

    final metadata = resource.metadata;

    if (authorized_gid == null ||
        resource.has_extended_acl ||
        metadata.uid != administrator_uid ||
        metadata.gid != authorized_gid ||
        metadata.type != DarwinFileType.directory ||
        metadata.permissions != data_permissions ||
        await Directory(data_directory).resolveSymbolicLinks() !=
            data_directory) {
      throw FileSystemException(
        'Rudra requires a canonical administrator-owned '
        '1770 data directory belonging to its authorized group.',
        data_directory,
      );
    }

    return true;
  }

  /// Checks whether the protected runtime parent is established.
  ///
  /// [authorized_gid] identifies the recognized Rudra group.
  ///
  /// Returns false when the data directory or runtime parent
  /// has not yet been established.
  ///
  /// Throws [FileSystemException] for unsafe existing resources.
  Future<bool> has_runtime_parent(int? authorized_gid) async {
    if (!await has_data_directory(authorized_gid)) {
      return false;
    }

    final resource = inspect_entry(runtime_directory);

    if (resource == null) {
      return false;
    }

    final metadata = resource.metadata;

    if (resource.has_extended_acl ||
        metadata.uid != administrator_uid ||
        metadata.gid != authorized_gid ||
        metadata.type != DarwinFileType.directory ||
        metadata.permissions != runtime_permissions) {
      throw FileSystemException(
        'Rudra requires a protected administrator-owned '
        '0750 runtime parent.',
        runtime_directory,
      );
    }

    return true;
  }

  /// Checks whether shared SQLite filesystem resources are established.
  ///
  /// [authorized_gid] identifies the recognized Rudra group.
  ///
  /// Returns false when the database is absent and no orphaned
  /// auxiliary resources exist.
  ///
  /// Validates the database and any existing WAL and SHM files.
  /// Auxiliary files may be owned by an administrator or a host user.
  ///
  /// Throws [FileSystemException] for unsafe resources or orphaned
  /// SQLite auxiliary files.
  ///
  /// Does not open SQLite or inspect its application schema.
  Future<bool> has_database(int? authorized_gid) async {
    if (!await has_data_directory(authorized_gid)) {
      return false;
    }

    final database = inspect_entry(database_path);

    final auxiliaries = ['$database_path-wal', '$database_path-shm'];

    if (database == null) {
      for (final path in auxiliaries) {
        if (inspect_entry(path) != null) {
          throw FileSystemException(
            'Orphaned SQLite auxiliary resource requires '
            'administrator inspection.',
            path,
          );
        }
      }

      return false;
    }

    _validate_database_resource(
      path: database_path,
      authorized_gid: authorized_gid!,
      resource: database,
      require_administrator: true,
    );

    for (final path in auxiliaries) {
      final resource = inspect_entry(path);

      if (resource != null) {
        _validate_database_resource(
          path: path,
          authorized_gid: authorized_gid,
          resource: resource,
          require_administrator: false,
        );
      }
    }

    return true;
  }

  /// Validates each existing SQLite file independently for destructive removal.
  ///
  /// A prior purge may have already removed some files.
  Future<Map<String, DarwinStatSnapshot>> database_removal_entries(
    int? authorized_gid,
  ) async {
    if (!await has_data_directory(authorized_gid)) return const {};
    final entries = <String, DarwinStatSnapshot>{};
    for (final path in [
      '$database_path-wal',
      '$database_path-shm',
      database_path,
    ]) {
      final resource = inspect_entry(path);
      if (resource == null) continue;
      _validate_database_resource(
        path: path,
        authorized_gid: authorized_gid!,
        resource: resource,
        require_administrator: path == database_path,
      );
      entries[path] = resource.metadata;
    }
    return entries;
  }

  /// Validates one observed SQLite filesystem resource.
  ///
  /// [path] identifies the resource.
  /// [authorized_gid] identifies its required group.
  /// [resource] supplies the observed native metadata.
  /// [require_administrator] determines whether administrator
  /// ownership is mandatory.
  ///
  /// Throws [FileSystemException] for incompatible metadata.
  void _validate_database_resource({
    required String path,
    required int authorized_gid,
    required ({DarwinStatSnapshot metadata, bool has_extended_acl}) resource,
    required bool require_administrator,
  }) {
    final metadata = resource.metadata;

    if (resource.has_extended_acl ||
        metadata.gid != authorized_gid ||
        metadata.type != DarwinFileType.regular_file ||
        metadata.permissions != database_permissions ||
        metadata.links != 1 ||
        (require_administrator && metadata.uid != administrator_uid)) {
      throw FileSystemException(
        'Rudra requires an authorized group-accessible '
        '0660 database resource.',
        path,
      );
    }
  }
}
