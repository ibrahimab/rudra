import 'dart:convert';
import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';

import 'macos_launch_agent_configuration.dart';

/// Reports incompatible managed service configuration or filesystem
/// resources that Rudra must not silently adopt, repair or replace.
final class MacOsLaunchAgentConfigurationConflict implements Exception {
  /// Creates a conflict describing [message] at [path].
  const MacOsLaunchAgentConfigurationConflict(this.message, this.path);

  /// Description of the incompatible resource.
  final String message;

  /// Pathname of the incompatible resource.
  final String path;

  /// Returns a diagnostic description of the conflict.
  @override
  String toString() => 'LaunchAgent configuration conflict: $message ($path)';
}

/// Read-only observation of the managed LaunchAgent configuration.
///
/// [path] identifies the resolved configuration location.
/// [configuration] is null only when managed configuration is absent.
///
/// Incompatible resources and unsuccessful native inspections
/// propagate as failures instead of being represented as absence.
typedef MacOsLaunchAgentConfigurationObservation = ({
  String path,
  MacOsLaunchAgentConfiguration? configuration,
});

/// Internal configuration observation retaining native resource identity.
///
/// [directory] describes the LaunchAgents directory when present.
/// [file] describes the recognized managed configuration when present.
typedef _ConfigurationObservation = ({
  String path,
  DarwinStatSnapshot? directory,
  DarwinStatSnapshot? file,
  MacOsLaunchAgentConfiguration? configuration,
});

/// Manages the native Rudra LaunchAgent configuration file.
///
/// Resolves the managed user's configured home directory through
/// Darwin identity services rather than environment variables.
///
/// Configuration inspection and mutation require execution under
/// the managed non-root operating-system identity.
///
/// Existing incompatible resources are never deliberately replaced.
/// Uninstallation removes only recognized Rudra configuration and
/// preserves its containing directories and unrelated resources.
///
/// This capability does not inspect or modify native service
/// registration, activation policy or process execution.
///
/// The caller must serialize cooperating configuration mutations
/// and establish appropriate native service lifecycle prerequisites.
///
/// Path-based validation does not protect against deliberate
/// concurrent filesystem manipulation by the managed user.
///
/// Example:
/// ```dart
/// final store = MacOsLaunchAgentConfigurationStore(
///   user: user,
/// );
///
/// await store.install();
///
/// final observation = await store.inspect();
/// print(observation.configuration?.start_on_login);
/// ```
final class MacOsLaunchAgentConfigurationStore {
  /// Creates an inactive configuration store for [user].
  ///
  /// [home_directory] optionally substitutes native home resolution.
  /// [effective_uid] optionally substitutes effective identity resolution.
  ///
  /// Alternative capabilities support trusted isolated testing.
  ///
  /// Throws [ArgumentError] for an invalid managed identity.
  MacOsLaunchAgentConfigurationStore({
    required DarwinUserIdentity user,
    DarwinHomeDirectory? home_directory,
    int Function()? effective_uid,
  }) : _user = user,
       _home_directory = home_directory ?? DarwinHomeDirectory(),
       _effective_uid = effective_uid ?? macos_effective_uid {
    if (user.uid <= 0 || user.primary_gid < 0) {
      throw ArgumentError.value(
        user,
        'user',
        'Expected a valid non-root service identity.',
      );
    }
  }

  /// Trusted native identity whose configuration is managed.
  final DarwinUserIdentity _user;

  /// Resolves the configured home directory of the managed account.
  final DarwinHomeDirectory _home_directory;

  /// Resolves the effective identity of the calling process.
  final int Function() _effective_uid;

  /// Native administrator UID.
  static const _administrator_uid = 0;

  /// Darwin ENOENT.
  static const _entry_missing = 2;

  /// POSIX 0600 for managed configuration files.
  static const _file_permissions = DarwinMode.owner_read_write;

  /// POSIX 0700 for newly created private directories.
  static const _private_directory_permissions =
      DarwinMode.owner_read_write | DarwinMode.owner_execute;

  /// Permission bits allowing non-owner modification.
  static const _non_owner_write =
      DarwinMode.group_write | DarwinMode.other_write;

  /// Special permission bits prohibited on managed directories.
  static const _special_permissions = 0x0E00;

  /// Upper bound for recognized configuration content.
  static const _maximum_configuration_bytes = 4096;

  /// Prefix used for private same-filesystem staging directories.
  static const _staging_prefix = '.rudra-launch-agent-';

  /// Inspects the current managed configuration without mutation.
  ///
  /// Returns its resolved pathname and recognized configuration.
  /// A null configuration indicates confirmed absence.
  ///
  /// Incompatible resources, identity failures and native inspection
  /// failures propagate.
  Future<MacOsLaunchAgentConfigurationObservation> inspect() async {
    final observation = await _observe();

    return (path: observation.path, configuration: observation.configuration);
  }

  /// Establishes the default managed service configuration.
  ///
  /// Existing recognized configuration remains unchanged, including
  /// an explicitly enabled automatic login startup policy.
  ///
  /// Creates the LaunchAgents directory when absent.
  /// Does not create or modify the user's home or Library directory.
  ///
  /// Incompatible resources and unsuccessful publication propagate.
  Future<void> install() async {
    var before = await _observe();

    if (before.configuration != null) {
      return;
    }

    if (before.directory == null) {
      final directory = File(before.path).parent.path;

      // Create only the missing LaunchAgents directory.
      // Do not adopt existing resources through mkdir -p.
      await _execute('/bin/mkdir', ['-m', '0700', directory]);

      final current = await _observe();

      if (current.path != before.path ||
          current.directory == null ||
          current.configuration != null) {
        throw MacOsLaunchAgentConfigurationConflict(
          'Configuration resources changed during directory creation.',
          before.path,
        );
      }

      before = current;
    }

    await _publish(
      before: before,
      configuration: const MacOsLaunchAgentConfiguration(),
    );
  }

  /// Updates the recognized automatic login startup configuration.
  ///
  /// [enabled] determines the new configured startup policy.
  ///
  /// Requires existing recognized configuration.
  /// An already satisfied policy requires no filesystem modification.
  ///
  /// The caller must establish that changing the native configuration
  /// is safe before invoking this operation.
  ///
  /// Incompatible resources and unsuccessful replacement propagate.
  Future<void> set_start_on_login(bool enabled) async {
    final before = await _observe();

    final configuration = before.configuration;

    if (configuration == null) {
      throw MacOsLaunchAgentConfigurationConflict(
        'Managed configuration is not installed.',
        before.path,
      );
    }

    if (configuration.start_on_login == enabled) {
      return;
    }

    await _publish(
      before: before,
      configuration: MacOsLaunchAgentConfiguration(start_on_login: enabled),
    );
  }

  /// Removes the recognized managed configuration file.
  ///
  /// Requires the caller to establish appropriate native lifecycle
  /// prerequisites before removal.
  ///
  /// An absent configuration requires no filesystem modification.
  /// Containing directories and unrelated entries remain unchanged.
  ///
  /// Incompatible resources and unsuccessful removal propagate.
  Future<void> uninstall() async {
    final before = await _observe();

    if (before.configuration == null) {
      return;
    }

    final current = await _observe();

    _require_unchanged(before, current);

    _require_managed_identity();

    // Remove only the recognized configuration entry.
    File(before.path).deleteSync();

    final after = await _observe();

    if (after.path != before.path || after.configuration != null) {
      throw MacOsLaunchAgentConfigurationConflict(
        'Managed configuration removal could not be verified.',
        before.path,
      );
    }
  }

  /// Resolves and validates the managed filesystem resources.
  ///
  /// Revalidates effective identity and native account attributes.
  ///
  /// Returns the recognized configuration and its observed
  /// filesystem identity.
  ///
  /// Throws on incompatible resources or unverifiable observations.
  Future<_ConfigurationObservation> _observe() async {
    _require_managed_identity();

    final home = await _home_directory.resolve(_user);

    _require_managed_identity();

    await _validate_home_boundary(home);

    final library = '$home/Library';

    await _require_directory(
      library,
      require_user_owner: true,
      allow_protective_acl: true,
    );

    final agents = '$library/LaunchAgents';

    final path = '$agents/${MacOsLaunchAgentConfiguration.file_name}';

    if (_inspect_entry(agents) == null) {
      return (path: path, directory: null, file: null, configuration: null);
    }

    final directory = await _require_directory(
      agents,
      require_user_owner: true,
    );

    final resource = _inspect_entry(path);

    if (resource == null) {
      return (
        path: path,
        directory: directory,
        file: null,
        configuration: null,
      );
    }

    final file = _require_configuration_file(path);

    final configuration = _read_configuration(path);

    final current = _require_configuration_file(path);

    if (!_same_file(file, current)) {
      throw MacOsLaunchAgentConfigurationConflict(
        'Managed configuration changed during inspection.',
        path,
      );
    }

    return (
      path: path,
      directory: directory,
      file: current,
      configuration: configuration,
    );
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
  Future<void> _validate_home_boundary(String home) async {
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
      await _require_directory(path);
    }

    await _require_directory(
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
  Future<DarwinStatSnapshot> _require_directory(
    String path, {
    bool require_user_owner = false,
    bool allow_protective_acl = false,
  }) async {
    final resource = _inspect_entry(path);

    if (resource == null) {
      throw MacOsLaunchAgentConfigurationConflict(
        'Required directory is absent.',
        path,
      );
    }

    final metadata = resource.metadata;

    final valid_owner =
        metadata.uid == _user.uid ||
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

  /// Checks whether [path] has only the recognized macOS
  /// deletion-protection ACL.
  ///
  /// Uses native ACL presentation conservatively. Unexpected output
  /// never authorizes an otherwise unsupported ACL.
  ///
  /// Does not remove or modify existing ACL entries.
  Future<bool> _has_protective_acl(String path) async {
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

  /// Validates managed configuration file metadata at [path].
  ///
  /// Requires a user-owned regular file with exact POSIX 0600
  /// permissions, one hard link and no extended ACL.
  ///
  /// Returns validated native file metadata.
  ///
  /// Throws when the resource is missing or incompatible.
  DarwinStatSnapshot _require_configuration_file(String path) {
    final resource = _inspect_entry(path);

    if (resource == null ||
        resource.has_extended_acl ||
        resource.metadata.type != DarwinFileType.regular_file ||
        resource.metadata.uid != _user.uid ||
        resource.metadata.permissions != _file_permissions ||
        resource.metadata.links != 1 ||
        resource.metadata.logical_size_bytes > _maximum_configuration_bytes) {
      throw MacOsLaunchAgentConfigurationConflict(
        'Managed configuration has incompatible native metadata.',
        path,
      );
    }

    return resource.metadata;
  }

  /// Reads and recognizes the managed configuration at [path].
  ///
  /// Reads a bounded amount of content and recognizes only the
  /// exact supported canonical ASCII representations.
  ///
  /// Returns the recognized immutable configuration.
  ///
  /// Throws [MacOsLaunchAgentConfigurationConflict] for
  /// unsupported or incompatible content.
  MacOsLaunchAgentConfiguration _read_configuration(String path) {
    final file = File(path).openSync();

    try {
      final bytes = file.readSync(_maximum_configuration_bytes + 1);

      if (bytes.length > _maximum_configuration_bytes) {
        throw MacOsLaunchAgentConfigurationConflict(
          'Managed configuration exceeds its supported size.',
          path,
        );
      }

      final configuration = MacOsLaunchAgentConfiguration.recognize(
        ascii.decode(bytes),
      );

      if (configuration == null) {
        throw MacOsLaunchAgentConfigurationConflict(
          'Managed configuration content is not recognized.',
          path,
        );
      }

      return configuration;
    } on FormatException {
      throw MacOsLaunchAgentConfigurationConflict(
        'Managed configuration encoding is incompatible.',
        path,
      );
    } finally {
      file.closeSync();
    }
  }

  /// Publishes [configuration] relative to the observed [before] state.
  ///
  /// Prepares the complete configuration privately on the destination
  /// filesystem before publication.
  ///
  /// Initial installation uses hard-link publication without
  /// deliberate replacement. Updates replace only the revalidated
  /// recognized configuration.
  ///
  /// The caller retains responsibility for cross-process serialization.
  ///
  /// Publication and verification failures propagate.
  Future<void> _publish({
    required _ConfigurationObservation before,
    required MacOsLaunchAgentConfiguration configuration,
  }) async {
    if (before.directory == null) {
      throw MacOsLaunchAgentConfigurationConflict(
        'LaunchAgents directory has not been established.',
        before.path,
      );
    }

    _require_managed_identity();

    final parent = File(before.path).parent;

    final stage = parent.createTempSync(_staging_prefix);

    final prepared = File(
      '${stage.path}/${MacOsLaunchAgentConfiguration.file_name}',
    );

    try {
      final metadata = await _require_directory(
        stage.path,
        require_user_owner: true,
      );

      if (metadata.permissions != _private_directory_permissions) {
        throw MacOsLaunchAgentConfigurationConflict(
          'Configuration staging directory is not private.',
          stage.path,
        );
      }

      prepared.createSync(exclusive: true);

      prepared.writeAsStringSync(
        configuration.render(),
        encoding: ascii,
        flush: true,
      );

      await _execute('/bin/chmod', ['0600', prepared.path]);

      _require_configuration_file(prepared.path);

      final verified = _read_configuration(prepared.path);

      if (verified.start_on_login != configuration.start_on_login) {
        throw MacOsLaunchAgentConfigurationConflict(
          'Prepared configuration verification failed.',
          prepared.path,
        );
      }

      final current = await _observe();

      _require_unchanged(before, current);

      _require_managed_identity();

      if (before.file == null) {
        // Publish the prepared filename into the verified parent.
        // Without -f, ln refuses an existing destination entry.
        await _execute('/bin/ln', [prepared.path, parent.path]);
      } else {
        // Replace the previously recognized configuration using
        // a same-filesystem rename rather than editing it in place.
        prepared.renameSync(before.path);
      }
    } finally {
      // Remove only this operation's prepared file and staging
      // directory. Never recursively delete LaunchAgents contents.
      if (_inspect_entry(prepared.path) != null) {
        prepared.deleteSync();
      }

      stage.deleteSync();
    }

    final after = await _observe();

    if (after.path != before.path ||
        after.configuration?.start_on_login != configuration.start_on_login) {
      throw MacOsLaunchAgentConfigurationConflict(
        'Published configuration could not be verified.',
        before.path,
      );
    }
  }

  /// Confirms that [current] still represents the previously
  /// observed [before] configuration and containing directory.
  ///
  /// Throws when resource identity, content or native metadata
  /// changed before the intended mutation.
  void _require_unchanged(
    _ConfigurationObservation before,
    _ConfigurationObservation current,
  ) {
    final original_directory = before.directory;
    final current_directory = current.directory;

    final original_file = before.file;
    final current_file = current.file;

    final same_directory =
        original_directory != null &&
        current_directory != null &&
        _same_entry(original_directory, current_directory);

    final same_file = original_file == null
        ? current_file == null
        : current_file != null && _same_file(original_file, current_file);

    if (before.path != current.path ||
        !same_directory ||
        !same_file ||
        before.configuration?.start_on_login !=
            current.configuration?.start_on_login) {
      throw MacOsLaunchAgentConfigurationConflict(
        'Configuration resources changed before mutation.',
        before.path,
      );
    }
  }

  /// Compares the native filesystem identities of [first] and [second].
  ///
  /// Returns true when device and inode identifiers agree.
  bool _same_entry(DarwinStatSnapshot first, DarwinStatSnapshot second) =>
      first.device_id == second.device_id && first.inode == second.inode;

  /// Compares observed file identity and modification evidence.
  ///
  /// Returns true when [first] and [second] retain the same native
  /// identity, metadata, size and modification timestamp.
  bool _same_file(DarwinStatSnapshot first, DarwinStatSnapshot second) =>
      _same_entry(first, second) &&
      first.mode == second.mode &&
      first.uid == second.uid &&
      first.gid == second.gid &&
      first.links == second.links &&
      first.logical_size_bytes == second.logical_size_bytes &&
      first.modification_time.seconds == second.modification_time.seconds &&
      first.modification_time.nanoseconds ==
          second.modification_time.nanoseconds;

  /// Inspects the native entry at [path] without following its
  /// final symbolic link.
  ///
  /// Returns null only when Darwin reports ENOENT.
  ///
  /// Other native inspection failures propagate.
  ({DarwinStatSnapshot metadata, bool has_extended_acl})? _inspect_entry(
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

  /// Requires execution under the managed non-root native identity.
  ///
  /// Throws [StateError] before accessing configuration resources
  /// when the calling identity is incompatible.
  void _require_managed_identity() {
    if (_effective_uid() != _user.uid) {
      throw StateError(
        'LaunchAgent configuration requires effective UID '
        '${_user.uid}.',
      );
    }
  }

  /// Executes the native [executable] with explicit [arguments].
  ///
  /// Revalidates the managed effective identity before execution.
  ///
  /// Does not invoke a shell or attempt privilege escalation.
  ///
  /// Throws [FileSystemException] for unsuccessful exit statuses.
  /// Native process execution failures propagate.
  Future<void> _execute(String executable, List<String> arguments) async {
    _require_managed_identity();

    final result = await Process.run(
      executable,
      arguments,
      runInShell: false,
      environment: const {'LC_ALL': 'C'},
    );

    if (result.exitCode != 0) {
      throw FileSystemException(
        'Native configuration operation failed.',
        executable,
        OSError(result.stderr.toString().trim(), result.exitCode),
      );
    }
  }
}
