import 'dart:convert';
import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';

import '../macos_launch_agent_configuration.dart';
import 'macos_launch_agent_configuration_conflict.dart';
import 'macos_launch_agent_configuration_inspector.dart';
import 'macos_launch_agent_configuration_observation.dart';
import 'macos_launch_agent_directory_validation.dart';

/// Performs explicit managed LaunchAgent configuration mutations.
///
/// Consumes the configuration inspector for resource validation,
/// consistency checks and subsequent verification.
///
/// Existing incompatible resources are never deliberately replaced.
///
/// The caller must serialize cooperating configuration mutations
/// and establish appropriate native service lifecycle prerequisites.
///
/// This capability does not manage native service registration,
/// activation policy or process execution.
///
/// Path-based resource validation does not establish protection
/// against deliberate concurrent modification by the managed user.
///
/// Example:
/// ```dart
/// final writer = MacOsLaunchAgentConfigurationWriter(
///   inspector: inspector,
/// );
///
/// var before = await inspector.inspect();
///
/// if (before.directory == null) {
///   before = await writer.create_directory(before);
/// }
///
/// await writer.publish(
///   before: before,
///   configuration: const MacOsLaunchAgentConfiguration(),
/// );
/// ```
final class MacOsLaunchAgentConfigurationWriter {
  /// Creates an inactive configuration writer.
  ///
  /// [inspector] supplies native resource observations and the
  /// shared managed identity and validation policy.
  const MacOsLaunchAgentConfigurationWriter({
    required MacOsLaunchAgentConfigurationInspector inspector,
  }) : _inspector = inspector;

  /// Configuration inspection and consistency validation capability.
  final MacOsLaunchAgentConfigurationInspector _inspector;

  /// POSIX 0700 for newly created private directories.
  static const _private_directory_permissions =
      DarwinMode.owner_read_write | DarwinMode.owner_execute;

  /// Prefix used for private same-filesystem staging directories.
  static const _staging_prefix = '.rudra-launch-agent-';

  /// Shared native identity and filesystem validation policy.
  MacOsLaunchAgentDirectoryValidation get _validation =>
      _inspector.directory_validation;

  /// Creates the missing LaunchAgents directory described by [before].
  ///
  /// Revalidates absence immediately before directory creation.
  ///
  /// Does not create or modify the managed user's home or Library
  /// directory.
  ///
  /// Returns a fresh snapshot of the established directory.
  ///
  /// Existing resources, changed observations and unsuccessful
  /// directory creation propagate as failures.
  Future<MacOsLaunchAgentConfigurationSnapshot> create_directory(
    MacOsLaunchAgentConfigurationSnapshot before,
  ) async {
    if (before.directory != null ||
        before.file != null ||
        before.configuration != null) {
      throw MacOsLaunchAgentConfigurationConflict(
        'LaunchAgents directory creation requires an absent resource.',
        before.path,
      );
    }

    final current = await _inspector.inspect();

    _inspector.require_unchanged(before, current);

    final directory = File(before.path).parent.path;

    // Create only the missing LaunchAgents directory.
    // Do not adopt existing resources through mkdir -p.
    await _execute('/bin/mkdir', ['-m', '0700', directory]);

    final after = await _inspector.inspect();

    if (after.path != before.path ||
        after.directory == null ||
        after.directory!.permissions != _private_directory_permissions ||
        after.configuration != null) {
      throw MacOsLaunchAgentConfigurationConflict(
        'Configuration resources changed during directory creation.',
        before.path,
      );
    }

    return after;
  }

  /// Publishes [configuration] relative to the observed [before] state.
  ///
  /// Requires an established, validated LaunchAgents directory.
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
  Future<void> publish({
    required MacOsLaunchAgentConfigurationSnapshot before,
    required MacOsLaunchAgentConfiguration configuration,
  }) async {
    if (before.directory == null) {
      throw MacOsLaunchAgentConfigurationConflict(
        'LaunchAgents directory has not been established.',
        before.path,
      );
    }

    // Reject stale resource observations before creating staging
    // resources, and repeat validation immediately before publication.
    final initial = await _inspector.inspect();

    _inspector.require_unchanged(before, initial);

    _validation.require_managed_identity();

    final parent = File(before.path).parent;

    final stage = parent.createTempSync(_staging_prefix);

    final prepared = File(
      '${stage.path}/${MacOsLaunchAgentConfiguration.file_name}',
    );

    try {
      final metadata = await _validation.require_directory(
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

      await _execute('/bin/chmod', [
        MacOsLaunchAgentConfigurationInspector.file_permissions
            .toRadixString(8)
            .padLeft(4, '0'),
        prepared.path,
      ]);

      final verified = _inspector.inspect_file(prepared.path);

      if (verified.configuration.start_on_login !=
          configuration.start_on_login) {
        throw MacOsLaunchAgentConfigurationConflict(
          'Prepared configuration verification failed.',
          prepared.path,
        );
      }

      final current = await _inspector.inspect();

      _inspector.require_unchanged(before, current);

      _validation.require_managed_identity();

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
      if (_validation.inspect_entry(prepared.path) != null) {
        prepared.deleteSync();
      }

      stage.deleteSync();
    }

    final after = await _inspector.inspect();

    if (after.path != before.path ||
        after.configuration?.start_on_login != configuration.start_on_login) {
      throw MacOsLaunchAgentConfigurationConflict(
        'Published configuration could not be verified.',
        before.path,
      );
    }
  }

  /// Removes the recognized managed configuration described by [before].
  ///
  /// Requires an existing recognized configuration and a fresh
  /// matching resource observation.
  ///
  /// Removes only the managed file. Containing directories and
  /// unrelated resources remain unchanged.
  ///
  /// The caller must establish appropriate native lifecycle
  /// prerequisites before removal.
  ///
  /// Changed resources and unsuccessful removal propagate.
  Future<void> remove(MacOsLaunchAgentConfigurationSnapshot before) async {
    if (before.directory == null ||
        before.file == null ||
        before.configuration == null) {
      throw MacOsLaunchAgentConfigurationConflict(
        'Managed configuration removal requires an installed file.',
        before.path,
      );
    }

    final current = await _inspector.inspect();

    _inspector.require_unchanged(before, current);

    _validation.require_managed_identity();

    // Remove only the recognized configuration entry.
    File(before.path).deleteSync();

    final after = await _inspector.inspect();

    if (after.path != before.path || after.configuration != null) {
      throw MacOsLaunchAgentConfigurationConflict(
        'Managed configuration removal could not be verified.',
        before.path,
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
    _validation.require_managed_identity();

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
