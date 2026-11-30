import 'dart:convert';
import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';

import '../macos_launch_agent_configuration.dart';
import 'macos_launch_agent_configuration_conflict.dart';
import 'macos_launch_agent_configuration_observation.dart';
import 'macos_launch_agent_directory_validation.dart';

/// Establishes read-only observations of managed LaunchAgent
/// configuration and its native filesystem resources.
///
/// Directory validation supplies the trusted native identity and
/// filesystem boundary.
///
/// Configuration inspection recognizes only supported canonical
/// Rudra definitions.
///
/// Incompatible resources and unsuccessful native inspections
/// are never interpreted as confirmed absence.
///
/// Example:
/// ```dart
/// final inspector = MacOsLaunchAgentConfigurationInspector(
///   directory_validation: validation,
/// );
///
/// final snapshot = await inspector.inspect();
/// print(snapshot.configuration?.start_on_login);
/// ```
final class MacOsLaunchAgentConfigurationInspector {
  /// Creates an inactive configuration inspector.
  ///
  /// [directory_validation] supplies the shared managed identity
  /// and native filesystem validation policy.
  const MacOsLaunchAgentConfigurationInspector({
    required this.directory_validation,
  });

  /// Shared native identity and directory validation capability.
  final MacOsLaunchAgentDirectoryValidation directory_validation;

  /// POSIX 0600 for managed configuration files.
  static const file_permissions = DarwinMode.owner_read_write;

  /// Upper bound for recognized configuration content.
  static const _maximum_configuration_bytes = 4096;

  /// Resolves and inspects the managed configuration.
  ///
  /// Returns an immutable native resource snapshot containing
  /// recognized configuration and observed filesystem identities.
  ///
  /// Missing LaunchAgents directories or managed configuration
  /// files are represented explicitly through nullable properties.
  ///
  /// Identity, directory, metadata and content failures propagate.
  ///
  /// This operation performs no filesystem mutation.
  Future<MacOsLaunchAgentConfigurationSnapshot> inspect() async {
    final home = await directory_validation.resolve_home();

    final library = '$home/Library';

    await directory_validation.require_directory(
      library,
      require_user_owner: true,
      allow_protective_acl: true,
    );

    final agents = '$library/LaunchAgents';

    final path = '$agents/${MacOsLaunchAgentConfiguration.file_name}';

    if (directory_validation.inspect_entry(agents) == null) {
      return (path: path, directory: null, file: null, configuration: null);
    }

    final directory = await directory_validation.require_directory(
      agents,
      require_user_owner: true,
    );

    if (directory_validation.inspect_entry(path) == null) {
      return (
        path: path,
        directory: directory,
        file: null,
        configuration: null,
      );
    }

    final observed = inspect_file(path);

    return (
      path: path,
      directory: directory,
      file: observed.metadata,
      configuration: observed.configuration,
    );
  }

  /// Inspects recognized configuration content at [path].
  ///
  /// The caller must previously validate the containing directory
  /// and establish that the pathname belongs to the managed
  /// configuration or its private staging resources.
  ///
  /// Validates native metadata before and after reading content.
  ///
  /// Returns the recognized configuration together with its
  /// observed filesystem identity.
  ///
  /// Throws when the file is absent, incompatible or changed
  /// during inspection.
  ({DarwinStatSnapshot metadata, MacOsLaunchAgentConfiguration configuration})
  inspect_file(String path) {
    final file = _require_configuration_file(path);

    final configuration = _read_configuration(path);

    final current = _require_configuration_file(path);

    if (!_same_file(file, current)) {
      throw MacOsLaunchAgentConfigurationConflict(
        'Managed configuration changed during inspection.',
        path,
      );
    }

    return (metadata: current, configuration: configuration);
  }

  /// Confirms that [current] still represents the previously
  /// observed [before] configuration and containing directory.
  ///
  /// Two absent directory observations are compatible. Existing
  /// directories must retain their native device and inode identity.
  ///
  /// Existing configuration files must retain their observed native
  /// identity, metadata, size, modification timestamp and recognized
  /// configuration policy.
  ///
  /// Throws [MacOsLaunchAgentConfigurationConflict] when the
  /// observed resources differ.
  ///
  /// This comparison does not itself perform filesystem inspection.
  /// Callers must supply a freshly obtained current snapshot.
  void require_unchanged(
    MacOsLaunchAgentConfigurationSnapshot before,
    MacOsLaunchAgentConfigurationSnapshot current,
  ) {
    final original_directory = before.directory;
    final current_directory = current.directory;

    final original_file = before.file;
    final current_file = current.file;

    final same_directory = original_directory == null
        ? current_directory == null
        : current_directory != null &&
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

  /// Validates managed configuration file metadata at [path].
  ///
  /// Requires a user-owned regular file with exact POSIX 0600
  /// permissions, one hard link and no extended ACL.
  ///
  /// Returns validated native file metadata.
  ///
  /// Throws when the resource is missing or incompatible.
  DarwinStatSnapshot _require_configuration_file(String path) {
    final resource = directory_validation.inspect_entry(path);

    if (resource == null ||
        resource.has_extended_acl ||
        resource.metadata.type != DarwinFileType.regular_file ||
        resource.metadata.uid != directory_validation.user.uid ||
        resource.metadata.permissions != file_permissions ||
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
    directory_validation.require_managed_identity();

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

  /// Compares the native filesystem identities of [first] and [second].
  ///
  /// Returns true when device and inode identifiers agree.
  bool _same_entry(DarwinStatSnapshot first, DarwinStatSnapshot second) =>
      first.device_id == second.device_id && first.inode == second.inode;

  /// Determines whether [first] and [second] retain equivalent
  /// native file identity, security and modification evidence.
  ///
  /// Returns false when any observed responsibility has changed.
  ///
  /// Matching observations do not constitute proof of identical
  /// file contents or protection against concurrent modification.
  bool _same_file(DarwinStatSnapshot first, DarwinStatSnapshot second) =>
      _same_entry(first, second) &&
      _same_security_metadata(first, second) &&
      _same_modification_evidence(first, second);

  /// Compares the security metadata of [first] and [second].
  ///
  /// Ownership and permission changes may invalidate the
  /// previously established resource authorization.
  ///
  /// Hard-link changes may introduce additional references to
  /// a resource that must remain independently managed.
  ///
  /// Returns true when all observed security properties agree.
  bool _same_security_metadata(
    DarwinStatSnapshot first,
    DarwinStatSnapshot second,
  ) =>
      first.mode == second.mode &&
      first.uid == second.uid &&
      first.gid == second.gid &&
      first.links == second.links;

  /// Compares the observed modification evidence of [first]
  /// and [second].
  ///
  /// Size and modification timestamps provide evidence of
  /// potential changes to file contents.
  ///
  /// These observations do not establish byte-for-byte
  /// content equivalence.
  ///
  /// Returns true when the observed modification properties agree.
  bool _same_modification_evidence(
    DarwinStatSnapshot first,
    DarwinStatSnapshot second,
  ) =>
      first.logical_size_bytes == second.logical_size_bytes &&
      first.modification_time.seconds == second.modification_time.seconds &&
      first.modification_time.nanoseconds ==
          second.modification_time.nanoseconds;
}
