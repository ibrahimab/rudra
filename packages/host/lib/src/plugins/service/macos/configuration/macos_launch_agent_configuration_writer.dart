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
  /// Validates the destination, prepares private configuration,
  /// publishes the verified resource and confirms its final state.
  ///
  /// Operation-owned staging resources are disposed of regardless
  /// of publication success.
  ///
  /// The caller retains responsibility for cross-process serialization.
  ///
  /// Preparation, publication, disposal and verification failures
  /// propagate to the caller.
  Future<void> publish({
    required MacOsLaunchAgentConfigurationSnapshot before,
    required MacOsLaunchAgentConfiguration configuration,
  }) async {
    await _validate_publication(before);

    _validation.require_managed_identity();

    final stage = File(before.path).parent.createTempSync(_staging_prefix);

    final prepared = File(
      '${stage.path}/${MacOsLaunchAgentConfiguration.file_name}',
    );

    try {
      await _prepare_configuration(
        stage: stage,
        prepared: prepared,
        configuration: configuration,
      );

      await _publish_configuration(before: before, prepared: prepared);
    } finally {
      _dispose_staging(stage: stage, prepared: prepared);
    }

    await _verify_publication(before: before, configuration: configuration);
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

  /// Validates the destination described by [before].
  ///
  /// Requires an established LaunchAgents directory and a fresh
  /// configuration observation matching the supplied snapshot.
  ///
  /// Throws [MacOsLaunchAgentConfigurationConflict] when the
  /// destination is absent, incompatible or has changed.
  ///
  /// Performs no filesystem mutation.
  Future<void> _validate_publication(
    MacOsLaunchAgentConfigurationSnapshot before,
  ) async {
    if (before.directory == null) {
      throw MacOsLaunchAgentConfigurationConflict(
        'LaunchAgents directory has not been established.',
        before.path,
      );
    }

    final current = await _inspector.inspect();

    _inspector.require_unchanged(before, current);
  }

  /// Prepares [configuration] inside the private [stage] directory.
  ///
  /// [prepared] identifies the configuration file owned by the
  /// current publication operation.
  ///
  /// Validates staging privacy, writes canonical configuration,
  /// establishes required permissions and verifies the result.
  ///
  /// Throws [MacOsLaunchAgentConfigurationConflict] for
  /// incompatible staging resources or verification failures.
  ///
  /// Native filesystem and command execution failures propagate.
  Future<void> _prepare_configuration({
    required Directory stage,
    required File prepared,
    required MacOsLaunchAgentConfiguration configuration,
  }) async {
    final metadata = await _validation.require_directory(
      stage.path,
      require_user_owner: true,
    );

    // Configuration preparation must remain private until the
    // complete resource has been validated for publication.
    if (metadata.permissions != _private_directory_permissions) {
      throw MacOsLaunchAgentConfigurationConflict(
        'Configuration staging directory is not private.',
        stage.path,
      );
    }

    _validation.require_managed_identity();

    prepared.createSync(exclusive: true);

    prepared.writeAsStringSync(
      configuration.render(),
      encoding: ascii,
      flush: true,
    );

    // Establish the exact managed file permissions independently
    // of the calling process's current file creation mask.
    await _execute('/bin/chmod', [
      MacOsLaunchAgentConfigurationInspector.file_permissions
          .toRadixString(8)
          .padLeft(4, '0'),
      prepared.path,
    ]);

    final verified = _inspector.inspect_file(prepared.path);

    if (verified.configuration.start_on_login != configuration.start_on_login) {
      throw MacOsLaunchAgentConfigurationConflict(
        'Prepared configuration verification failed.',
        prepared.path,
      );
    }
  }

  /// Publishes the privately [prepared] configuration.
  ///
  /// [before] identifies the previously observed destination state.
  ///
  /// Revalidates the destination immediately before mutation.
  ///
  /// Initial installation publishes without deliberately replacing
  /// an existing resource. Replacement requires an existing
  /// recognized configuration matching the supplied observation.
  ///
  /// Native publication and resource validation failures propagate.
  Future<void> _publish_configuration({
    required MacOsLaunchAgentConfigurationSnapshot before,
    required File prepared,
  }) async {
    await _validate_publication(before);

    _validation.require_managed_identity();

    if (before.file == null) {
      // Publish the prepared filename into the verified parent.
      // Without -f, ln refuses an existing destination entry.
      await _execute('/bin/ln', [prepared.path, File(before.path).parent.path]);

      return;
    }

    // Replace only the previously recognized configuration
    // through a same-filesystem rename.
    prepared.renameSync(before.path);
  }

  /// Disposes of the operation-owned [stage] directory and
  /// its [prepared] configuration file.
  ///
  /// The prepared file may already be absent following successful
  /// same-filesystem replacement.
  ///
  /// Does not recursively remove directories or remove unrelated
  /// LaunchAgents configuration resources.
  ///
  /// Native inspection and disposal failures propagate.
  void _dispose_staging({required Directory stage, required File prepared}) {
    _validation.require_managed_identity();

    // Initial publication retains the prepared hard link, whereas
    // replacement moves the prepared file into its destination.
    if (_validation.inspect_entry(prepared.path) != null) {
      prepared.deleteSync();
    }

    // Non-recursive removal deliberately rejects unexpected
    // staging directory contents.
    stage.deleteSync();
  }

  /// Verifies that [configuration] has been published at the
  /// managed destination described by [before].
  ///
  /// Obtains a fresh validated configuration observation.
  ///
  /// Throws [MacOsLaunchAgentConfigurationConflict] when the
  /// resolved destination or configured startup policy differs
  /// from the requested state.
  Future<void> _verify_publication({
    required MacOsLaunchAgentConfigurationSnapshot before,
    required MacOsLaunchAgentConfiguration configuration,
  }) async {
    final after = await _inspector.inspect();

    if (after.path != before.path ||
        after.configuration?.start_on_login != configuration.start_on_login) {
      throw MacOsLaunchAgentConfigurationConflict(
        'Published configuration could not be verified.',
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
