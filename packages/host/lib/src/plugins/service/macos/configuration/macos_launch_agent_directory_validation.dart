import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';

import 'macos_launch_agent_configuration_conflict.dart';

/// Validates the filesystem boundary of a managed macOS LaunchAgent.
///
/// Owns the managed operating-system identity, configured home
/// resolution, native directory validation and protective ACL policy.
///
/// Construction performs no native operations.
///
/// Existing directory ownership, permissions and ACLs are never
/// modified by this capability.
///
/// Path-based validation does not protect against deliberate
/// concurrent filesystem manipulation by the managed user.
///
/// Example:
/// ```dart
/// final validation = MacOsLaunchAgentDirectoryValidation(
///   user: user,
/// );
///
/// final home = await validation.resolve_home();
/// print(home);
/// ```
final class MacOsLaunchAgentDirectoryValidation {
  /// Creates an inactive directory validation capability.
  ///
  /// [user] identifies the managed non-root operating-system account.
  /// [home_directory] optionally substitutes native home resolution.
  /// [effective_uid] optionally substitutes effective identity resolution.
  ///
  /// Alternative capabilities support trusted isolated testing.
  ///
  /// Throws [ArgumentError] for an invalid managed identity.
  MacOsLaunchAgentDirectoryValidation({
    required this.user,
    DarwinHomeDirectory? home_directory,
    int Function()? effective_uid,
  }) : _home_directory = home_directory ?? DarwinHomeDirectory(),
       _effective_uid = effective_uid ?? macos_effective_uid {
    if (user.uid <= 0 || user.primary_gid < 0) {
      throw ArgumentError.value(
        user,
        'user',
        'Expected a valid non-root service identity.',
      );
    }
  }

  /// Trusted native identity whose service resources are managed.
  final DarwinUserIdentity user;

  /// Resolves the managed account's configured home directory.
  final DarwinHomeDirectory _home_directory;

  /// Resolves the effective identity of the calling process.
  final int Function() _effective_uid;

  /// Native administrator UID.
  static const _administrator_uid = 0;

  /// Darwin ENOENT, indicating a missing filesystem entry.
  static const _entry_missing = 2;

  /// Permission bits allowing non-owner modification.
  static const _non_owner_write =
      DarwinMode.group_write | DarwinMode.other_write;

  /// Special permission bits prohibited on managed directories.
  static const _special_permissions = 0x0E00;

  /// Resolves and validates the managed account's home directory.
  ///
  /// Revalidates effective identity before and after native account
  /// resolution.
  ///
  /// Returns the configured canonical home pathname after validating
  /// its filesystem boundary.
  ///
  /// Identity resolution and filesystem validation failures propagate.
  Future<String> resolve_home() async {
    require_managed_identity();

    final home = await _home_directory.resolve(user);

    require_managed_identity();

    await validate_home_boundary(home);

    return home;
  }

  /// Validates the configured [home] directory and its ancestors.
  ///
  /// Ancestors must be canonical directories controlled by the
  /// administrator or managed user.
  ///
  /// The home directory itself must belong to the managed user.
  /// Its standard deletion-protection ACL is permitted.
  ///
  /// No ancestor ownership or permission is modified.
  Future<void> validate_home_boundary(String home) async {
    require_managed_identity();

    final ancestors = <String>[];

    var directory = Directory(home).parent;

    while (true) {
      ancestors.add(directory.path);

      final parent = directory.parent;

      if (parent.path == directory.path) {
        break;
      }

      directory = parent;
    }

    // Validate from the filesystem root towards the managed user.
    for (final path in ancestors.reversed) {
      await require_directory(path);
    }

    await require_directory(
      home,
      require_user_owner: true,
      allow_protective_acl: true,
    );
  }

  /// Validates the native directory at [path].
  ///
  /// [require_user_owner] prohibits administrator ownership when
  /// the directory belongs to the managed user.
  ///
  /// [allow_protective_acl] permits only the recognized standard
  /// macOS deletion-protection ACL.
  ///
  /// Returns validated native directory metadata.
  ///
  /// Throws when the directory is absent, symbolic, incompatible
  /// or cannot be inspected reliably.
  Future<DarwinStatSnapshot> require_directory(
    String path, {
    bool require_user_owner = false,
    bool allow_protective_acl = false,
  }) async {
    final resource = inspect_entry(path);

    if (resource == null) {
      throw MacOsLaunchAgentConfigurationConflict(
        'Required directory is absent.',
        path,
      );
    }

    final metadata = resource.metadata;

    final valid_owner =
        metadata.uid == user.uid ||
        (!require_user_owner && metadata.uid == _administrator_uid);

    if (metadata.type != DarwinFileType.directory ||
        !valid_owner ||
        (metadata.permissions & _non_owner_write) != 0 ||
        (metadata.permissions & _special_permissions) != 0 ||
        Directory(path).resolveSymbolicLinksSync() != path) {
      throw MacOsLaunchAgentConfigurationConflict(
        'Required directory has incompatible native metadata.',
        path,
      );
    }

    if (resource.has_extended_acl &&
        (!allow_protective_acl || !await _has_protective_acl(path))) {
      throw MacOsLaunchAgentConfigurationConflict(
        'Required directory has an unsupported extended ACL.',
        path,
      );
    }

    return metadata;
  }

  /// Inspects the native entry at [path] without following its
  /// final symbolic link.
  ///
  /// Requires execution under the managed native identity.
  ///
  /// Returns null only when Darwin reports ENOENT.
  ///
  /// Other native inspection failures propagate.
  ({DarwinStatSnapshot metadata, bool has_extended_acl})? inspect_entry(
    String path,
  ) {
    require_managed_identity();

    try {
      return DarwinLStat().inspect_security(path);
    } on FileSystemException catch (error) {
      if (error.osError?.errorCode == _entry_missing) {
        return null;
      }

      rethrow;
    }
  }

  /// Requires execution under the managed non-root native identity.
  ///
  /// Throws [StateError] before accessing configuration resources
  /// when the calling identity is incompatible.
  void require_managed_identity() {
    if (_effective_uid() != user.uid) {
      throw StateError(
        'LaunchAgent configuration requires effective UID '
        '${user.uid}.',
      );
    }
  }

  /// Checks whether [path] has only the recognized macOS
  /// deletion-protection ACL.
  ///
  /// Uses native ACL presentation conservatively. Unexpected output
  /// never authorizes an otherwise unsupported ACL.
  ///
  /// Does not remove or modify existing ACL entries.
  Future<bool> _has_protective_acl(String path) async {
    require_managed_identity();

    final result = await Process.run(
      '/bin/ls',
      ['-lde', path],
      runInShell: false,
      environment: const {'LC_ALL': 'C'},
    );

    if (result.exitCode != 0 || result.stdout is! String) {
      return false;
    }

    final lines = (result.stdout as String).trimRight().split('\n');

    if (lines.length != 2) {
      return false;
    }

    final entry = lines.last.trim();

    return entry == '0: group:everyone deny delete' ||
        entry == '0: everyone deny delete';
  }
}
