import 'dart:io';

import 'package:rudra_persistence_sqlite/rudra_persistence_sqlite.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';

import '../../../../storage/macos/macos_authorized_group.dart';
import '../../../../storage/macos/macos_storage_validation.dart';

/// Identifies an independently provisioned shared storage resource.
///
/// Example
///
/// The database and runtime parent can be inspected independently so a plan
/// reports which provisioned resource actually needs work.
enum MacOsSharedStorageResource {
  /// Administrator-owned machine-wide storage directory.
  data_directory,

  /// Shared WAL-mode SQLite database.
  database,

  /// Administrator-owned parent of private user runtime directories.
  runtime_parent,
}

/// Establishes individual native shared storage resources.
///
/// Uses the same filesystem requirements as production host startup.
/// Existing incompatible resources are rejected rather than repaired.
///
/// The caller must retain exclusive machine-wide installation ownership
/// throughout native mutation and subsequent verification.
///
/// Construction performs no native operations.
///
/// Example:
/// ```dart
/// import 'package:rudra_host/src/install/steps/storage/macos/macos_shared_storage_provisioner.dart';
/// import 'package:rudra_platform_macos/rudra_platform_macos.dart';
///
/// Future<void> main() async {
///   final provisioner = MacOsSharedStorageProvisioner.production(
///     directory_services: DarwinDirectoryServices(),
///   ); // returns: MacOsSharedStorageProvisioner
///
///   final exists = await provisioner.is_satisfied(
///     MacOsSharedStorageResource.data_directory,
///   ); // returns: whether the provisioned data directory satisfies validation
/// }
/// ```
final class MacOsSharedStorageProvisioner {
  /// Configures shared storage provisioning.
  ///
  /// [validation] defines the managed storage layout and ownership.
  /// [resolve_group_id] resolves the independently authorized group,
  /// returning null when the group has not yet been established.
  /// [prepare_database] optionally substitutes creation of a fresh
  /// staged SQLite database for isolated testing.
  ///
  /// Use [MacOsSharedStorageProvisioner.production] for production resources.
  MacOsSharedStorageProvisioner({
    required MacOsStorageValidation validation,
    required Future<int?> Function() resolve_group_id,
    void Function(File)? prepare_database,
  }) : _validation = validation,
       _resolve_group_id = resolve_group_id,
       _prepare_database =
           prepare_database ?? SqliteDatabaseProvisioner.create_empty;

  /// Creates an inactive production storage provisioner.
  ///
  /// [directory_services] supplies trusted authorization group resolution.
  /// Production paths and administrator ownership are fixed by the
  /// native storage validation defaults.
  factory MacOsSharedStorageProvisioner.production({
    required DarwinDirectoryServices directory_services,
  }) {
    return MacOsSharedStorageProvisioner(
      validation: const MacOsStorageValidation(),
      resolve_group_id: () async {
        final group = await MacOsAuthorizedGroup.resolve(directory_services);

        return group?.gid;
      },
    );
  }

  /// Shared native filesystem validation capability.
  final MacOsStorageValidation _validation;

  /// Resolves the current authorized storage group.
  final Future<int?> Function() _resolve_group_id;

  /// Establishes an empty SQLite database inside private staging.
  final void Function(File) _prepare_database;

  /// POSIX 0700 for newly created private staging directories.
  static const _private_directory_permissions =
      DarwinMode.owner_read_write | DarwinMode.owner_execute;

  /// Prefix distinguishing installer-owned temporary staging directories.
  static const _staging_prefix = '.rudra-install-';

  /// Checks whether [resource] satisfies its provisioning requirements.
  ///
  /// Returns false when the resource is safely absent.
  ///
  /// Missing prerequisite resources are permitted during planning.
  ///
  /// Throws [FileSystemException] for unsafe resources or incompatible
  /// SQLite headers. Native identity inspection failures propagate.
  ///
  /// Performs no resource mutation.
  Future<bool> is_satisfied(MacOsSharedStorageResource resource) async {
    await _validation.validate_ancestor_boundary();

    final gid = await _resolve_group_id();

    return _observe(resource, gid);
  }

  /// Inspects the resource without opening or changing SQLite.
  Future<List<String>> removal_paths(
    MacOsSharedStorageResource resource,
  ) async {
    await _validation.validate_ancestor_boundary();
    final gid = await _resolve_group_id();
    switch (resource) {
      case MacOsSharedStorageResource.data_directory:
        if (!await _validation.has_data_directory(gid)) return [];
        final path = _validation.data_directory;
        final allowed = {
          _validation.runtime_directory,
          _validation.database_path,
          '${_validation.database_path}-wal',
          '${_validation.database_path}-shm',
        };
        for (final entry in Directory(path).listSync(followLinks: false)) {
          if (!allowed.contains(entry.path)) {
            throw FileSystemException(
              'Unexpected shared storage entry.',
              entry.path,
            );
          }
        }
        return [path];
      case MacOsSharedStorageResource.database:
        final entries = await _validation.database_removal_entries(gid);
        if (entries.containsKey(_validation.database_path)) {
          SqliteDatabaseProvisioner.verify_wal_header(
            File(_validation.database_path),
          );
        }
        return entries.keys.toList();
      case MacOsSharedStorageResource.runtime_parent:
        return await _validation.has_runtime_parent(gid)
            ? [_validation.runtime_directory]
            : [];
    }
  }

  /// Removes only the identified storage resource.
  Future<void> remove(MacOsSharedStorageResource resource) async {
    _require_administrator();
    final paths = await removal_paths(resource);
    if (paths.isEmpty) return;
    if (resource != MacOsSharedStorageResource.database) {
      Directory(paths.single).deleteSync();
      return;
    }

    final gid = await _resolve_group_id();
    final entries = await _validation.database_removal_entries(gid);
    for (final path in paths) {
      final first = entries[path];
      final current = (await _validation.database_removal_entries(gid))[path];
      if (first == null || current == null || !first.is_same_entry(current)) {
        throw FileSystemException(
          'SQLite resource changed during removal.',
          path,
        );
      }
      File(path).deleteSync();
    }
  }

  /// Explicitly establishes the specified shared storage [resource].
  ///
  /// Revalidates native resource state and authorization immediately
  /// before mutation.
  ///
  /// Already satisfied resources remain unchanged.
  ///
  /// Requires the configured administrator identity for mutation
  /// and an established authorization group.
  ///
  /// Throws [FileSystemException] for incompatible resources,
  /// missing prerequisites or unsuccessful native operations.
  ///
  /// Previously established resources are not rolled back on failure.
  Future<void> install(MacOsSharedStorageResource resource) async {
    await _validation.validate_ancestor_boundary();

    final gid = await _resolve_group_id();

    if (await _observe(resource, gid)) {
      return;
    }

    _require_administrator();

    if (gid == null) {
      throw FileSystemException(
        'The prerequisite Rudra authorization group is missing.',
        _validation.data_directory,
      );
    }

    switch (resource) {
      case MacOsSharedStorageResource.data_directory:
        await _create_directory(
          path: _validation.data_directory,
          gid: gid,
          permissions: MacOsStorageValidation.data_permissions,
        );

      case MacOsSharedStorageResource.runtime_parent:
        await _require_data_directory(gid);

        await _create_directory(
          path: _validation.runtime_directory,
          gid: gid,
          permissions: MacOsStorageValidation.runtime_permissions,
        );

      case MacOsSharedStorageResource.database:
        await _require_data_directory(gid);

        await _create_database(gid);
    }

    // Confirm that filesystem publication established the requested
    // resource before returning to the portable installer.
    if (!await _observe(resource, gid)) {
      throw FileSystemException(
        'Shared storage provisioning could not be verified.',
        _validation.data_directory,
      );
    }
  }

  /// Observes [resource] using the supplied authorization [gid].
  ///
  /// Returns false for safely absent resources.
  /// Rejects incompatible existing resources without mutation.
  Future<bool> _observe(MacOsSharedStorageResource resource, int? gid) async {
    switch (resource) {
      case MacOsSharedStorageResource.data_directory:
        return _validation.has_data_directory(gid);

      case MacOsSharedStorageResource.runtime_parent:
        return _validation.has_runtime_parent(gid);

      case MacOsSharedStorageResource.database:
        final exists = await _validation.has_database(gid);

        if (exists) {
          SqliteDatabaseProvisioner.verify_wal_header(
            File(_validation.database_path),
          );
        }

        return exists;
    }
  }

  /// Requires the configured administrator's effective identity.
  ///
  /// Throws [FileSystemException] without attempting escalation
  /// when the calling process lacks the required identity.
  void _require_administrator() {
    if (macos_effective_uid() != _validation.administrator_uid) {
      throw FileSystemException(
        'Shared storage provisioning requires '
        'administrator authorization.',
        _validation.data_directory,
      );
    }
  }

  /// Requires the established shared directory for [gid].
  ///
  /// Throws [FileSystemException] when the prerequisite directory
  /// is missing or unsafe.
  Future<void> _require_data_directory(int gid) async {
    if (!await _validation.has_data_directory(gid)) {
      throw FileSystemException(
        'The prerequisite shared data directory is missing.',
        _validation.data_directory,
      );
    }
  }

  /// Creates a new directory at [path].
  ///
  /// [gid] identifies its required group.
  /// [permissions] defines its final native mode.
  ///
  /// Requires a trusted parent that prevents other users from
  /// replacing an administrator-owned entry.
  ///
  /// Existing directories are not adopted or modified.
  /// Failed operations may retain partially established resources.
  Future<void> _create_directory({
    required String path,
    required int gid,
    required int permissions,
  }) async {
    if (MacOsStorageValidation.inspect_entry(path) != null) {
      throw FileSystemException(
        'Refusing to replace an existing storage resource.',
        path,
      );
    }

    // mkdir without -p rejects an existing destination rather
    // than treating it as a successfully created resource.
    await _execute('/bin/mkdir', [
      '-m',
      _mode_argument(_private_directory_permissions),
      path,
    ]);

    final created = _require_owned_entry(
      path: path,
      type: DarwinFileType.directory,
    );

    if (created.permissions != _private_directory_permissions ||
        await Directory(path).resolveSymbolicLinks() != path) {
      throw FileSystemException(
        'New storage directory is not private and canonical.',
        path,
      );
    }

    await _assign_metadata(
      path: path,
      original: created,
      gid: gid,
      permissions: permissions,
    );
  }

  /// Creates and publishes a fresh shared SQLite database for [gid].
  ///
  /// SQLite initialization occurs only inside a private temporary
  /// directory on the destination filesystem.
  ///
  /// Publication never replaces an existing destination.
  ///
  /// Cleanup removes only the installer-owned staging directory.
  /// Existing shared database resources remain untouched.
  Future<void> _create_database(int gid) async {
    final stage = await Directory(_validation.data_directory)
        .createTemp(_staging_prefix);

    final staged_directory = _require_owned_entry(
      path: stage.path,
      type: DarwinFileType.directory,
    );

    if (staged_directory.permissions != _private_directory_permissions ||
        await stage.resolveSymbolicLinks() != stage.path) {
      throw FileSystemException(
        'SQLite staging directory is not private and canonical.',
        stage.path,
      );
    }

    try {
      final database = File(
        '${stage.path}/${MacOsResourceLayout.database_name}',
      );

      _prepare_database(database);

      final created = _require_owned_entry(
        path: database.path,
        type: DarwinFileType.regular_file,
      );

      SqliteDatabaseProvisioner.verify_wal_header(database);

      await _assign_metadata(
        path: database.path,
        original: created,
        gid: gid,
        permissions: MacOsStorageValidation.database_permissions,
      );

      // Revalidate the destination immediately before publication.
      // Unexpected existing database or auxiliary resources block
      // the operation rather than being overwritten.
      await _require_data_directory(gid);

      if (await _validation.has_database(gid)) {
        throw FileSystemException(
          'Refusing to replace an existing shared database.',
          _validation.database_path,
        );
      }

      // Supply the destination directory explicitly. ln establishes
      // an entry using the source basename and fails if that entry
      // already exists. No force or replacement option is supplied.
      await _execute('/bin/ln', [database.path, _validation.data_directory]);
    } finally {
      // The staging directory is private and administrator-owned.
      // Removing its hard link does not remove the published entry.
      await stage.delete(recursive: true);
    }
  }

  /// Requires a newly established administrator-owned [path].
  ///
  /// [type] identifies the expected native resource type.
  ///
  /// Returns the validated native identity.
  ///
  /// Throws [FileSystemException] for unexpected ownership,
  /// symbolic links, ACLs or multiply linked regular files.
  DarwinStatSnapshot _require_owned_entry({
    required String path,
    required DarwinFileType type,
  }) {
    final resource = MacOsStorageValidation.inspect_entry(path);

    if (resource == null ||
        resource.has_extended_acl ||
        resource.metadata.uid != _validation.administrator_uid ||
        resource.metadata.type != type ||
        (type == DarwinFileType.regular_file && resource.metadata.links != 1)) {
      throw FileSystemException(
        'Newly established storage resource is unsafe.',
        path,
      );
    }

    return resource.metadata;
  }

  /// Assigns final metadata to a newly established resource at [path].
  ///
  /// [original] identifies the resource created by this operation.
  /// [gid] identifies the required authorized group.
  /// [permissions] defines the final native mode.
  ///
  /// Verifies resource identity after each native mutation.
  /// Existing unrelated resources must never be supplied here.
  Future<void> _assign_metadata({
    required String path,
    required DarwinStatSnapshot original,
    required int gid,
    required int permissions,
  }) async {
    _require_same_entry(
      original,
      _require_owned_entry(path: path, type: original.type),
      path,
    );

    await _execute('/usr/bin/chgrp', ['-h', gid.toString(), path]);

    final grouped = _require_owned_entry(path: path, type: original.type);

    _require_same_entry(original, grouped, path);

    // Verify the group before exposing group-accessible permissions.
    if (grouped.gid != gid) {
      throw FileSystemException(
        'Unable to establish the authorized storage group.',
        path,
      );
    }

    await _execute('/bin/chmod', [_mode_argument(permissions), path]);

    final established = _require_owned_entry(path: path, type: original.type);

    _require_same_entry(original, established, path);

    if (established.gid != gid || established.permissions != permissions) {
      throw FileSystemException(
        'Unable to establish final storage permissions.',
        path,
      );
    }
  }

  /// Verifies that [current] identifies the same entry as [original].
  ///
  /// [path] supplies the associated resource location for diagnostics.
  ///
  /// Throws [FileSystemException] when device or inode identity changes.
  void _require_same_entry(
    DarwinStatSnapshot original,
    DarwinStatSnapshot current,
    String path,
  ) {
    if (original.device_id != current.device_id ||
        original.inode != current.inode) {
      throw FileSystemException(
        'Native storage resource identity changed.',
        path,
      );
    }
  }

  /// Formats native [permissions] as a four-digit octal mode.
  String _mode_argument(int permissions) {
    return permissions.toRadixString(8).padLeft(4, '0');
  }

  /// Executes an absolute native [executable] with explicit [arguments].
  ///
  /// Does not invoke a shell or attempt privilege escalation.
  ///
  /// Throws [FileSystemException] for unsuccessful exit statuses.
  /// Native process creation failures propagate.
  Future<void> _execute(String executable, List<String> arguments) async {
    final result = await Process.run(executable, arguments, runInShell: false);

    if (result.exitCode != 0) {
      throw FileSystemException(
        'Native shared storage provisioning failed.',
        arguments.last,
        OSError(
          '$executable: ${result.stderr.toString().trim()}',
          result.exitCode,
        ),
      );
    }
  }
}
