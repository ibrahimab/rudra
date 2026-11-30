import '../macos_launch_agent_configuration.dart';
import '../macos_launch_agent_configuration_store.dart';

import 'macos_launchctl_service_diagnostic.dart';

/// Compares supported launchctl observations with the managed LaunchAgent.
///
/// The caller checks the service target and parses the diagnostic body before
/// the comparison. Managed lifecycle operations also require consistent
/// process evidence from the interpreter.
///
/// Example:
/// ```dart
/// final diagnostic = MacOsLaunchctlServiceDiagnostic.read(service_body);
/// if (diagnostic != null) {
///   final matches = MacOsLaunchctlRegistrationCompatibility.matches(
///     diagnostic: diagnostic,
///     uid: managed_uid,
///     configuration: installed_configuration,
///   );
///   print(switch (matches) {
///     true => 'Compatible visible registration',
///     false => 'Incompatible registration',
///     null => 'Insufficient registration evidence',
///   });
/// }
/// ```
abstract final class MacOsLaunchctlRegistrationCompatibility {
  /// Observed scalar settings that explicitly change activation or execution.
  static const _incompatible_scalars = {
    'run interval',
    'working directory',
    'stdin path',
    'stdout path',
    'stderr path',
  };

  /// Observed blocks that describe additional activation sources.
  static const _activation_blocks = {
    'sockets',
    'endpoints',
    'event triggers',
    'event channels',
  };

  /// Properties that enable extra activation, restart or lifecycle behavior.
  static const _incompatible_properties = {
    'keepalive',
    'start on fs mount',
    'wait for debugger',
    'supports transactions',
    'supports pressured exit',
    'launch only once',
  };

  /// Captures the user ID and audit session ID in `gui/<uid> [<asid>]`.
  static final _graphical_domain = RegExp(r'^gui/([0-9]+) \[([1-9][0-9]*)\]$');

  /// Accepts the octal digits of a printed process creation mask.
  static final _octal_mask = RegExp(r'^[0-7]{1,4}$');

  /// Captures a direct entry in the printed job environment.
  static final _job_variable = RegExp(
    r'^\t\t([A-Za-z_][A-Za-z0-9_]*) => (.*)$',
  );

  /// Returns true for compatible visible evidence, false for a recognized
  /// difference, or null when the supported observations are insufficient.
  ///
  /// [diagnostic] describes the loaded definition. [uid] identifies its
  /// intended GUI domain. [configuration] supplies the canonical on-disk
  /// definition and its pathname, when available.
  ///
  /// launchctl does not escape argument newlines, so even exact printed
  /// arguments do not attest the underlying argument vector or definition.
  static bool? matches({
    required MacOsLaunchctlServiceDiagnostic diagnostic,
    required int uid,
    required MacOsLaunchAgentConfigurationObservation? configuration,
  }) {
    final expected = configuration?.configuration;
    if (configuration == null || expected == null) {
      return null;
    }

    final checks = [
      _matches_identity(diagnostic, configuration.path),
      _matches_domain(diagnostic, uid),
      _matches_mask(diagnostic.scalar('umask')),
      _matches_properties(diagnostic.scalar('properties'), expected),
      _matches_environment(diagnostic),
      _matches_visible_overrides(diagnostic),
    ];

    // Report incompatibility only after all required comparisons have
    // interpretable evidence. An unknown comparison takes precedence.
    if (checks.contains(null)) {
      return null;
    }
    return checks.every((comparison) => comparison == true);
  }

  /// Requires the loaded pathname, type, program and printed argument order.
  ///
  /// The program and its first argument are both reported by launchctl.
  /// Each must independently match the canonical executable.
  static bool? _matches_identity(
    MacOsLaunchctlServiceDiagnostic diagnostic,
    String expected_path,
  ) {
    final path = diagnostic.scalar('path');
    final type = diagnostic.scalar('type');
    final program = diagnostic.scalar('program');
    final arguments = diagnostic.arguments;
    if (path == null ||
        path.isEmpty ||
        type == null ||
        type.isEmpty ||
        program == null ||
        program.isEmpty ||
        arguments == null ||
        arguments.isEmpty) {
      return null;
    }

    const executable = MacOsLaunchAgentConfiguration.executable_path;
    const expected_arguments = [executable, 'host', 'start', '--foreground'];
    if (path != expected_path ||
        type != 'LaunchAgent' ||
        program != executable ||
        arguments.length != expected_arguments.length) {
      return false;
    }
    for (var index = 0; index < arguments.length; index++) {
      if (arguments[index] != expected_arguments[index]) {
        return false;
      }
    }
    return true;
  }

  /// Confirms agreement between the target UID and reported session fields.
  ///
  /// A disagreement within the printed session fields is ambiguous.
  /// A consistent GUI domain for another UID is incompatible.
  static bool? _matches_domain(
    MacOsLaunchctlServiceDiagnostic diagnostic,
    int uid,
  ) {
    final domain = _graphical_domain.firstMatch(
      diagnostic.scalar('domain') ?? '',
    );
    final asid = diagnostic.scalar('asid');
    if (domain == null || asid != domain[2]) {
      return null;
    }
    return domain[1] == '$uid';
  }

  /// Compares the explicit native umask, which launchctl renders in octal.
  ///
  /// launchctl can omit an unset mask, leaving its value unknown.
  static bool? _matches_mask(String? mask) {
    if (mask == null || !_octal_mask.hasMatch(mask)) {
      return null;
    }
    return int.parse(mask, radix: 8) ==
        MacOsLaunchAgentConfiguration.creation_mask;
  }

  /// Compares the flags that describe inferred program and activation.
  ///
  /// A malformed property list or a repeated lifecycle flag leaves the
  /// evidence unknown. Unrelated flags carry no compatibility evidence.
  static bool? _matches_properties(
    String? properties,
    MacOsLaunchAgentConfiguration expected,
  ) {
    if (properties == null) {
      return null;
    }

    // launchctl can print an empty properties value for an explicit Program.
    final values = properties.isEmpty ? <String>[] : properties.split(' | ');
    final lifecycle_properties = <String>{};
    for (final value in values) {
      if (value.isEmpty || value.trim() != value || value.contains('|')) {
        return null;
      }

      final relevant =
          value == 'inferred program' ||
          value == 'runatload' ||
          _incompatible_properties.contains(value);
      if (relevant && !lifecycle_properties.add(value)) {
        return null;
      }
    }

    return !lifecycle_properties.any(_incompatible_properties.contains) &&
        lifecycle_properties.contains('inferred program') &&
        lifecycle_properties.contains('runatload') == expected.start_on_login;
  }

  /// Confirms visible job environment identity and rejects job overrides.
  ///
  /// Default and inherited values belong to the graphical session.
  /// Only the job block supplies evidence about the loaded job environment.
  static bool? _matches_environment(
    MacOsLaunchctlServiceDiagnostic diagnostic,
  ) {
    final block = diagnostic.block('environment');
    if (block == null) {
      return null;
    }

    final job = <String, String>{};
    for (final line in block) {
      final entry = _job_variable.firstMatch(line);
      if (entry == null) {
        return null;
      }

      final key = entry[1]!;
      // launchctl can print injected and job-supplied logging values
      // together. Neither contributes to managed lifecycle evidence.
      if (key == 'OSLogRateLimit') {
        continue;
      }
      if (job.containsKey(key)) {
        return null;
      }
      job[key] = entry[2]!;
    }

    final service_name = job['XPC_SERVICE_NAME'];
    if (service_name == null || service_name.isEmpty) {
      return null;
    }
    return job.length == 1 &&
        service_name == MacOsLaunchAgentConfiguration.label;
  }

  /// Rejects recognizable extra activation sources and execution overrides.
  ///
  /// A malformed marker, repeated field or empty activation block leaves
  /// evidence unknown. Incidental fields never participate in this check.
  static bool? _matches_visible_overrides(
    MacOsLaunchctlServiceDiagnostic diagnostic,
  ) {
    var has_override = false;
    for (final name in _incompatible_scalars.where(diagnostic.has_field)) {
      final value = diagnostic.scalar(name);
      if (value == null || value.isEmpty) {
        return null;
      }
      has_override = true;
    }
    for (final name in _activation_blocks.where(diagnostic.has_field)) {
      final block = diagnostic.structured_block(name);
      if (block == null || !block.any((line) => line.isNotEmpty)) {
        return null;
      }
      has_override = true;
    }
    return !has_override;
  }
}
