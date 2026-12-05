import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';

import '../../../../storage/macos/macos_storage_validation.dart';
import '../host_executable_bundle.dart';

/// Establishes the machine-wide macOS executable bundle.
///
/// Preserves the relative layout and file contents of an explicitly
/// supplied production bundle.
///
/// Existing installed resources are reused only when their native
/// metadata and, when supplied, source bundle contents agree.
///
/// New resources are prepared privately on the destination
/// filesystem before publication.
///
/// The caller must retain exclusive machine-wide installation
/// ownership throughout mutation and subsequent verification.
///
/// Source artifacts and their controlling identities must be
/// trusted by the installation administrator.
///
/// Example:
/// ```dart
/// import 'dart:io';
///
/// import 'package:rudra_host/src/install/steps/executable/host_executable_bundle.dart';
/// import 'package:rudra_host/src/install/steps/executable/macos/macos_executable_bundle_provisioner.dart';
///
/// Future<void> main() async {
///   const provisioner = MacOsExecutableBundleProvisioner();
///   // returns: MacOsExecutableBundleProvisioner
///
///   final bundle = HostExecutableBundle(
///     directory: Directory('/workspace/rudra/build/rudra-cli/bundle'),
///   ); // returns: HostExecutableBundle
///
///   final installed = await provisioner.is_satisfied(bundle);
///   // returns: whether the installed app matches the supplied bundle
/// }
/// ```
final class MacOsExecutableBundleProvisioner {
  /// Creates an inactive native executable bundle provisioner.
  ///
  /// [validation] defines the trusted application support boundary
  /// and required administrator identity.
  ///
  /// [administrator_gid] identifies the group assigned to installed
  /// executable resources. Production uses the native wheel GID.
  ///
  /// [verify_signature] validates executable bundle integrity when supplied.
  /// Alternative values support trusted isolated composition and
  /// native filesystem tests.
  const MacOsExecutableBundleProvisioner({
    MacOsStorageValidation validation = const MacOsStorageValidation(),
    int administrator_gid = 0,
    Future<void> Function(String)? verify_signature,
  }) : _validation = validation,
       _administrator_gid = administrator_gid,
       _verify_signature = verify_signature;

  /// Trusted native storage ancestor and administrator definition.
  final MacOsStorageValidation _validation;

  /// Required group of installed executable resources.
  final int _administrator_gid;

  final Future<void> Function(String)? _verify_signature;

  /// POSIX 0644 for non-executable bundle files.
  static const file_permissions =
      DarwinMode.owner_read_write |
      DarwinMode.group_read |
      DarwinMode.other_read;

  /// POSIX 0755 for executable files and bundle directories.
  static const executable_permissions =
      file_permissions |
      DarwinMode.owner_execute |
      DarwinMode.group_execute |
      DarwinMode.other_execute;

  /// POSIX 0700 for the private staging boundary.
  static const _staging_permissions =
      DarwinMode.owner_read_write | DarwinMode.owner_execute;

  /// Permissions allowing modification by non-owner identities.
  static const _non_owner_write =
      DarwinMode.group_write | DarwinMode.other_write;

  /// POSIX special mode bits, including setuid, setgid and sticky.
  ///
  /// Source bundle entries must not request these permissions.
  static const _special_permissions = 0x0E00;

  /// Directory containing bundled native dynamic libraries.
  static const _library_directory = MacOsResourceLayout.library_relative_path;

  /// Filename prefix of the bundled SQLite dynamic library.
  static const _sqlite_library_prefix = 'libsqlite3.';

  /// Native macOS dynamic library filename suffix.
  static const _dynamic_library_suffix = '.dylib';

  /// Prefix identifying private executable preparation directories.
  static const _staging_prefix = '.rudra-bundle-install-';

  /// Absolute installed executable bundle directory.
  ///
  /// Production resolves to [MacOsResourceLayout.bundle_directory].
  /// Isolated composition uses the corresponding fixture sibling.
  String get bundle_directory =>
      '${Directory(_validation.data_directory).parent.path}/'
      '${MacOsResourceLayout.bundle_name}';

  /// Absolute installed production executable pathname.
  String get executable_path =>
      '$bundle_directory/'
      '${MacOsResourceLayout.executable_relative_path}';

  /// Checks whether an installed bundle satisfies its requirements.
  ///
  /// When [source] is supplied, verifies the source tree and compares
  /// installed resource names, types, permissions and file contents.
  ///
  /// Without a source, verifies installed filesystem structure
  /// and security metadata only.
  ///
  /// Returns false when installation is required and a valid
  /// source bundle is available.
  ///
  /// Throws [FileSystemException] for missing required source
  /// artifacts, incompatible installed contents or unsafe resources.
  ///
  /// Does not execute a bundle binary or mutate native resources.
  /// [allow_missing_source] permits inspecting absence before obtaining
  /// provisioning consent. Actual installation still requires a source.
  Future<bool> is_satisfied(
    HostExecutableBundle? source, {
    bool allow_missing_source = false,
  }) async {
    await _validation.validate_ancestor_boundary();

    final source_entries = source == null ? null : inspect_source(source);
    if (source != null) await _verify_signature?.call(source.directory_path);

    if (MacOsStorageValidation.inspect_entry(bundle_directory) == null) {
      if (source_entries == null && !allow_missing_source) {
        throw FileSystemException(
          'An executable bundle source is required.',
          bundle_directory,
        );
      }

      return false;
    }

    final installed_entries = _inspect_bundle(
      bundle_directory,
      installed: true,
    );

    await _verify_signature?.call(bundle_directory);

    if (source != null &&
        source_entries != null &&
        !await _matches(
          source_root: source.directory_path,
          source_entries: source_entries,
          installed_root: bundle_directory,
          installed_entries: installed_entries,
        )) {
      throw FileSystemException(
        'The installed executable bundle differs from the '
        'supplied source. Explicit upgrade is required.',
        bundle_directory,
      );
    }

    return true;
  }

  /// Fixed administrator-controlled location for an app being retired.
  String get retired_bundle_directory =>
      '$bundle_directory${MacOsResourceLayout.retired_bundle_suffix}';

  /// Inspects the signed bundle before any login unregistration or removal.
  Future<Map<String, String>> removal_manifest() async {
    await _validation.validate_ancestor_boundary();
    final parent = Directory(bundle_directory).parent;
    for (final entry in parent.listSync(followLinks: false)) {
      if (entry.path.startsWith('${parent.path}/$_staging_prefix')) {
        throw FileSystemException(
          'Unverified executable staging entry.',
          entry.path,
        );
      }
    }
    if (MacOsStorageValidation.inspect_entry(bundle_directory) == null)
      return {};
    final entries = _inspect_bundle(bundle_directory, installed: true);
    const known_entries = {
      '',
      'Contents',
      'Contents/Info.plist',
      'Contents/MacOS',
      MacOsResourceLayout.executable_relative_path,
      'Contents/Library',
      'Contents/Library/LaunchAgents',
      MacOsResourceLayout.login_agent_path,
      _library_directory,
      '$_library_directory/objective_c.dylib',
      'Contents/_CodeSignature',
      'Contents/_CodeSignature/CodeResources',
    };
    for (final entry in entries.entries) {
      final path = entry.key;
      final sqlite =
          path.startsWith('$_library_directory/$_sqlite_library_prefix') &&
          path.endsWith(_dynamic_library_suffix) &&
          entry.value.type == DarwinFileType.regular_file &&
          !path.substring(_library_directory.length + 1).contains('/');
      if (!known_entries.contains(path) && !sqlite) {
        throw FileSystemException(
          'Unexpected executable bundle entry.',
          _entry_path(bundle_directory, path),
        );
      }
    }
    await _verify_signature?.call(bundle_directory);
    return entries.map((path, entry) => MapEntry(path, _entry_identity(entry)));
  }

  /// Validates a staged bundle against the recorded signed bundle identities.
  Map<String, DarwinStatSnapshot> inspect_retired_bundle(
    Map<String, String> manifest,
  ) {
    final path = retired_bundle_directory;
    if (MacOsStorageValidation.inspect_entry(path) == null) return {};
    final entries = <String, DarwinStatSnapshot>{};
    _inspect_entry(
      root: path,
      relative_path: '',
      expected_uid: _validation.administrator_uid,
      installed: true,
      entries: entries,
    );
    for (final entry in entries.entries) {
      if (manifest[entry.key] != _entry_identity(entry.value)) {
        throw FileSystemException(
          'Unverified retired bundle entry.',
          _entry_path(path, entry.key),
        );
      }
    }
    return entries;
  }

  /// Retires the bundle and removes only its validated entries.
  Future<void> remove(Map<String, String> manifest) async {
    _require_administrator();
    final installed = await removal_manifest();
    final retired = inspect_retired_bundle(manifest);
    if (installed.isNotEmpty) {
      if (retired.isNotEmpty ||
          installed.length != manifest.length ||
          installed.entries.any(
            (entry) => manifest[entry.key] != entry.value,
          )) {
        throw FileSystemException(
          'Bundle changed after login confirmation.',
          bundle_directory,
        );
      }
      Directory(bundle_directory).renameSync(retired_bundle_directory);
    }
    final entries = inspect_retired_bundle(manifest);
    // Traversal adds parents before children. Reverse it to remove only
    // individual files and empty directories, including on retry.
    for (final entry in entries.entries.toList().reversed) {
      final path = _entry_path(retired_bundle_directory, entry.key);
      final current = MacOsStorageValidation.inspect_entry(path);
      if (current == null ||
          current.has_extended_acl ||
          !entry.value.is_same_entry(current.metadata) ||
          current.metadata.permissions != entry.value.permissions ||
          current.metadata.uid != entry.value.uid ||
          current.metadata.gid != entry.value.gid ||
          current.metadata.type != entry.value.type ||
          (current.metadata.type == DarwinFileType.regular_file &&
              current.metadata.links != 1)) {
        throw FileSystemException('Retired bundle entry changed.', path);
      }
      if (current.metadata.type == DarwinFileType.directory) {
        Directory(path).deleteSync();
      } else {
        File(path).deleteSync();
      }
    }
  }

  String _entry_identity(DarwinStatSnapshot entry) =>
      '${entry.device_id}:${entry.inode}';

  /// Establishes the executable bundle from [source].
  ///
  /// Existing verified resources remain unchanged.
  ///
  /// Requires administrator authorization when mutation is needed.
  ///
  /// Copies the complete source layout into private staging,
  /// establishes native ownership and permissions, verifies the
  /// prepared contents and publishes the completed bundle.
  ///
  /// Existing destination resources are never deliberately replaced.
  ///
  /// Throws [FileSystemException] for incompatible source or
  /// destination resources and unsuccessful native operations.
  ///
  /// Native process and filesystem failures propagate.
  Future<void> install(
    HostExecutableBundle? source, {
    Future<void> Function()? before_publish,
  }) async {
    if (await is_satisfied(source)) {
      return;
    }

    _require_administrator();

    if (source == null) {
      throw FileSystemException(
        'An executable bundle source is required.',
        bundle_directory,
      );
    }

    final source_entries = inspect_source(source);

    final parent = Directory(bundle_directory).parent;

    // Staging must reside on the destination filesystem so the
    // completed directory can be published through one rename.
    final stage = await parent.createTemp(_staging_prefix);

    _require_private_staging(stage.path);

    try {
      final prepared = '${stage.path}/bundle';

      await _copy_bundle(
        source_root: source.directory_path,
        source_entries: source_entries,
        destination_root: prepared,
      );

      final prepared_entries = _inspect_bundle(prepared, installed: true);
      await _verify_signature?.call(prepared);

      // Reobserve the source after copying. Verification checks
      // the actual staged bytes, not just successful copy results.
      final current_source = inspect_source(source);

      if (!await _matches(
        source_root: source.directory_path,
        source_entries: current_source,
        installed_root: prepared,
        installed_entries: prepared_entries,
      )) {
        throw FileSystemException(
          'Prepared executable bundle verification failed.',
          prepared,
        );
      }

      await _validation.validate_ancestor_boundary();

      if (MacOsStorageValidation.inspect_entry(bundle_directory) != null) {
        throw FileSystemException(
          'Refusing to replace an existing executable bundle.',
          bundle_directory,
        );
      }

      // The destination parent is administrator-controlled.
      // Exclusive installation ownership serializes cooperating
      // installers throughout the absence check and publication.
      await before_publish?.call();
      await Directory(prepared).rename(bundle_directory);

      if (!await is_satisfied(source)) {
        throw FileSystemException(
          'Published executable bundle could not be verified.',
          bundle_directory,
        );
      }
    } finally {
      // Only the private staging directory belongs to this
      // operation. A published bundle is outside this directory.
      await stage.delete(recursive: true);
    }
  }

  /// Inspects the explicitly supplied [source] bundle.
  ///
  /// Rejects overlapping source and destination trees, unsafe
  /// ancestors and incompatible source resources.
  ///
  /// Returns observed metadata indexed by relative bundle pathname.
  ///
  /// Trusted development tooling uses the same inspection before retaining
  /// a build. This operation reads metadata and performs no mutation.
  Map<String, DarwinStatSnapshot> inspect_source(HostExecutableBundle source) {
    final path = source.directory_path;

    if (!path.startsWith('/') ||
        path.contains('\u0000') ||
        path == bundle_directory ||
        path.startsWith('$bundle_directory/') ||
        bundle_directory.startsWith('$path/')) {
      throw FileSystemException(
        'Invalid or overlapping executable bundle source.',
        path,
      );
    }

    final entries = _inspect_bundle(path, installed: false);

    validate_source_ancestors(path: path, source_uid: entries['']!.uid);

    return entries;
  }

  /// Validates the ancestors controlling the source [path] without mutation.
  ///
  /// [path] may be a prospective source whose parent already exists.
  ///
  /// [source_uid] identifies the trusted owner of the source tree.
  ///
  /// Production requires canonical ancestors owned by the source
  /// owner or administrator, without non-owner write permissions.
  /// The standard macOS deletion-protection ACL is permitted on ancestors.
  ///
  /// Isolated composition verifies its explicitly trusted fixture
  /// boundary.
  ///
  /// Throws [FileSystemException] for incompatible ancestors.
  void validate_source_ancestors({
    required String path,
    required int source_uid,
  }) {
    var parent = Directory(path).parent;

    final production =
        _validation.data_directory == MacOsResourceLayout.data_directory;

    while (true) {
      final resource = MacOsStorageValidation.inspect_entry(parent.path);

      if (resource == null ||
          resource.metadata.type != DarwinFileType.directory ||
          (resource.metadata.uid != source_uid &&
              resource.metadata.uid != _validation.administrator_uid) ||
          (resource.metadata.permissions & _non_owner_write) != 0 ||
          parent.resolveSymbolicLinksSync() != parent.path ||
          (resource.has_extended_acl &&
              !darwin_has_only_delete_protection_acl(parent.path))) {
        throw FileSystemException(
          'Executable source requires trusted canonical ancestors.',
          parent.path,
        );
      }

      if (!production || parent.parent.path == parent.path) {
        return;
      }

      parent = parent.parent;
    }
  }

  /// Inspects the complete bundle tree rooted at [root].
  ///
  /// [installed] selects the installed ownership and permission
  /// requirements instead of source artifact requirements.
  ///
  /// Returns metadata indexed by relative path, including an empty
  /// relative pathname for the bundle root.
  ///
  /// Rejects symbolic links, multiply linked regular files,
  /// extended ACLs, unsafe ownership and unsupported entry types.
  Map<String, DarwinStatSnapshot> _inspect_bundle(
    String root, {
    required bool installed,
  }) {
    final resource = MacOsStorageValidation.inspect_entry(root);

    if (resource == null ||
        resource.metadata.type != DarwinFileType.directory ||
        Directory(root).resolveSymbolicLinksSync() != root) {
      throw FileSystemException(
        'A canonical executable bundle directory is required.',
        root,
      );
    }

    final expected_uid = installed
        ? _validation.administrator_uid
        : resource.metadata.uid;

    final entries = <String, DarwinStatSnapshot>{};

    _inspect_entry(
      root: root,
      relative_path: '',
      expected_uid: expected_uid,
      installed: installed,
      entries: entries,
    );

    _require_bundle_layout(entries, root);

    return entries;
  }

  /// Inspects one bundle entry and recursively visits directories.
  ///
  /// [root] and [relative_path] identify the native resource.
  /// [expected_uid] identifies its required owner.
  /// [installed] selects the applicable security requirements.
  /// [entries] receives validated resource observations.
  ///
  /// Does not follow symbolic links during directory traversal.
  /// Throws [FileSystemException] for unsafe or missing entries.
  void _inspect_entry({
    required String root,
    required String relative_path,
    required int expected_uid,
    required bool installed,
    required Map<String, DarwinStatSnapshot> entries,
  }) {
    final path = _entry_path(root, relative_path);

    final resource = MacOsStorageValidation.inspect_entry(path);

    if (resource == null) {
      throw FileSystemException('Executable bundle entry disappeared.', path);
    }

    final metadata = resource.metadata;

    final is_directory = metadata.type == DarwinFileType.directory;

    final is_file = metadata.type == DarwinFileType.regular_file;

    if (resource.has_extended_acl ||
        metadata.uid != expected_uid ||
        (!is_directory && !is_file) ||
        (is_file && metadata.links != 1) ||
        (metadata.permissions & _non_owner_write) != 0 ||
        (metadata.permissions & _special_permissions) != 0) {
      throw FileSystemException('Unsafe executable bundle resource.', path);
    }

    if (installed) {
      final valid_permissions = is_directory
          ? metadata.permissions == executable_permissions
          : metadata.permissions == file_permissions ||
                metadata.permissions == executable_permissions;

      if (metadata.gid != _administrator_gid || !valid_permissions) {
        throw FileSystemException(
          'Invalid installed executable bundle metadata.',
          path,
        );
      }
    }

    entries[relative_path] = metadata;

    if (!is_directory) {
      return;
    }

    // Visit each directory only after its own native type has
    // been validated. Never recursively traverse symbolic links.
    for (final child in Directory(path).listSync(followLinks: false)) {
      final child_relative_path = child.path.substring(root.length + 1);

      _inspect_entry(
        root: root,
        relative_path: child_relative_path,
        expected_uid: expected_uid,
        installed: installed,
        entries: entries,
      );
    }
  }

  /// Verifies the required executable and native library layout.
  ///
  /// [entries] supplies the observed bundle tree and [root]
  /// identifies its associated filesystem location.
  ///
  /// Requires an executable production entrypoint and a nonempty
  /// bundled SQLite dynamic library under the native library directory.
  ///
  /// This is structural validation, not executable authenticity,
  /// CPU architecture or dynamic linker compatibility validation.
  void _require_bundle_layout(
    Map<String, DarwinStatSnapshot> entries,
    String root,
  ) {
    const definitions = {
      'Contents/Info.plist': MacOsResourceLayout.info_plist,
      MacOsResourceLayout.login_agent_path:
          MacOsResourceLayout.login_agent_plist,
    };
    for (final MapEntry(key: path, value: content) in definitions.entries) {
      if (entries[path]?.type != DarwinFileType.regular_file ||
          File('$root/$path').readAsStringSync() != content) {
        throw FileSystemException(
          'The Rudra application definition is incompatible.',
          '$root/$path',
        );
      }
    }

    final executable = entries[MacOsResourceLayout.executable_relative_path];

    if (executable == null ||
        executable.type != DarwinFileType.regular_file ||
        executable.logical_size_bytes <= 0 ||
        (executable.permissions & DarwinMode.owner_execute) == 0) {
      throw FileSystemException(
        'The production Rudra executable is missing or invalid.',
        root,
      );
    }

    final library_directory = entries[_library_directory];

    if (library_directory == null ||
        library_directory.type != DarwinFileType.directory) {
      throw FileSystemException(
        'The executable bundle library directory is missing.',
        root,
      );
    }

    const library_prefix = '$_library_directory/';

    final contains_sqlite = entries.entries.any((entry) {
      if (!entry.key.startsWith(library_prefix)) {
        return false;
      }

      final filename = entry.key.substring(library_prefix.length);

      return !filename.contains('/') &&
          filename.startsWith(_sqlite_library_prefix) &&
          filename.endsWith(_dynamic_library_suffix) &&
          entry.value.type == DarwinFileType.regular_file &&
          entry.value.logical_size_bytes > 0;
    });

    if (!contains_sqlite) {
      throw FileSystemException(
        'The bundled SQLite native library is missing.',
        root,
      );
    }
  }

  /// Copies the complete source bundle into private staging.
  ///
  /// [source_root] identifies the trusted source tree.
  /// [source_entries] supplies its validated relative layout.
  /// [destination_root] identifies the new private bundle location.
  ///
  /// Copies file bytes rather than inheriting source ownership,
  /// permissions or extended ACLs.
  ///
  /// Native failures propagate. The caller owns staging cleanup.
  Future<void> _copy_bundle({
    required String source_root,
    required Map<String, DarwinStatSnapshot> source_entries,
    required String destination_root,
  }) async {
    for (final entry in source_entries.entries) {
      final destination = _entry_path(destination_root, entry.key);

      if (entry.value.type == DarwinFileType.directory) {
        await Directory(destination).create();

        continue;
      }

      final source_file = File(_entry_path(source_root, entry.key));

      final destination_file = File(destination);

      await destination_file.create(exclusive: true);

      // Streaming avoids loading the entire compiled executable
      // or a large native asset into memory at once.
      await source_file.openRead().pipe(destination_file.openWrite());
    }

    // Establish metadata after copying. Descendants are processed
    // before their parent directories.
    for (final entry in source_entries.entries.toList().reversed) {
      final path = _entry_path(destination_root, entry.key);

      await _assign_metadata(
        path: path,
        type: entry.value.type,
        permissions: _installed_permissions(entry.value),
      );
    }
  }

  /// Determines the normalized installed mode for [source].
  ///
  /// Directories and owner-executable files receive POSIX 0755.
  /// Other regular files receive POSIX 0644.
  int _installed_permissions(DarwinStatSnapshot source) {
    if (source.type == DarwinFileType.directory ||
        (source.permissions & DarwinMode.owner_execute) != 0) {
      return executable_permissions;
    }

    return file_permissions;
  }

  /// Assigns installed metadata to a newly created [path].
  ///
  /// [type] identifies its expected native resource type.
  /// [permissions] identifies its required final native mode.
  ///
  /// Only administrator-owned private staging resources may be
  /// supplied to this operation.
  ///
  /// Throws [FileSystemException] when metadata assignment or
  /// subsequent verification fails.
  Future<void> _assign_metadata({
    required String path,
    required DarwinFileType type,
    required int permissions,
  }) async {
    final original = _require_staged_entry(path, type);

    await _execute('/usr/bin/chgrp', [
      '-h',
      _administrator_gid.toString(),
      path,
    ]);

    await _execute('/bin/chmod', [
      permissions.toRadixString(8).padLeft(4, '0'),
      path,
    ]);

    final established = _require_staged_entry(path, type);

    if (established.device_id != original.device_id ||
        established.inode != original.inode ||
        established.gid != _administrator_gid ||
        established.permissions != permissions) {
      throw FileSystemException(
        'Executable bundle metadata verification failed.',
        path,
      );
    }
  }

  /// Validates a newly created staging resource at [path].
  ///
  /// [type] identifies its expected native filesystem type.
  ///
  /// Returns native metadata for an administrator-owned resource.
  ///
  /// Throws [FileSystemException] for unsafe ownership, links,
  /// extended ACLs or resource types.
  DarwinStatSnapshot _require_staged_entry(String path, DarwinFileType type) {
    final resource = MacOsStorageValidation.inspect_entry(path);

    if (resource == null ||
        resource.has_extended_acl ||
        resource.metadata.uid != _validation.administrator_uid ||
        resource.metadata.type != type ||
        (type == DarwinFileType.regular_file && resource.metadata.links != 1)) {
      throw FileSystemException(
        'Unsafe executable bundle staging resource.',
        path,
      );
    }

    return resource.metadata;
  }

  /// Verifies the private staging boundary at [path].
  ///
  /// Throws [FileSystemException] unless the staging directory
  /// is canonical, administrator-owned and protected by POSIX 0700.
  void _require_private_staging(String path) {
    final metadata = _require_staged_entry(path, DarwinFileType.directory);

    if (metadata.permissions != _staging_permissions ||
        Directory(path).resolveSymbolicLinksSync() != path) {
      throw FileSystemException(
        'Executable bundle staging must remain private.',
        path,
      );
    }
  }

  /// Compares the supplied source and installed bundle observations.
  ///
  /// [source_root] and [source_entries] identify the source tree.
  /// [installed_root] and [installed_entries] identify the
  /// prepared or published destination tree.
  ///
  /// Returns true only when relative layouts, resource types,
  /// normalized permissions and file contents agree.
  ///
  /// Native file comparison failures propagate.
  Future<bool> _matches({
    required String source_root,
    required Map<String, DarwinStatSnapshot> source_entries,
    required String installed_root,
    required Map<String, DarwinStatSnapshot> installed_entries,
  }) async {
    if (source_entries.length != installed_entries.length) {
      return false;
    }

    for (final entry in source_entries.entries) {
      final installed = installed_entries[entry.key];

      if (installed == null ||
          installed.type != entry.value.type ||
          installed.permissions != _installed_permissions(entry.value)) {
        return false;
      }

      if (entry.value.type == DarwinFileType.directory) {
        continue;
      }

      if (installed.logical_size_bytes != entry.value.logical_size_bytes) {
        return false;
      }

      // cmp performs byte-for-byte comparison without loading
      // complete executable artifacts into the Dart heap.
      final result = await Process.run('/usr/bin/cmp', [
        '-s',
        _entry_path(source_root, entry.key),
        _entry_path(installed_root, entry.key),
      ], runInShell: false);

      if (result.exitCode == 1) {
        return false;
      }

      if (result.exitCode != 0) {
        throw FileSystemException(
          'Executable bundle content comparison failed.',
          entry.key,
          OSError(result.stderr.toString().trim(), result.exitCode),
        );
      }
    }

    return true;
  }

  /// Resolves an observed [relative_path] beneath [root].
  ///
  /// An empty relative pathname identifies the bundle root.
  String _entry_path(String root, String relative_path) {
    return relative_path.isEmpty ? root : '$root/$relative_path';
  }

  /// Requires the configured administrator's effective identity.
  ///
  /// Throws [FileSystemException] without attempting privilege
  /// escalation when the caller lacks authorization.
  void _require_administrator() {
    if (macos_effective_uid() != _validation.administrator_uid) {
      throw FileSystemException(
        'Executable bundle installation requires '
        'administrator authorization.',
        bundle_directory,
      );
    }
  }

  /// Executes the native [executable] with explicit [arguments].
  ///
  /// Does not invoke a shell or attempt privilege escalation.
  ///
  /// Throws [FileSystemException] for unsuccessful exit statuses.
  /// Native process creation failures propagate.
  Future<void> _execute(String executable, List<String> arguments) async {
    final result = await Process.run(executable, arguments, runInShell: false);

    if (result.exitCode != 0) {
      throw FileSystemException(
        'Native executable bundle provisioning failed.',
        arguments.last,
        OSError(
          '$executable: ${result.stderr.toString().trim()}',
          result.exitCode,
        ),
      );
    }
  }
}
