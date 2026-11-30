import '../macos_launch_agent_configuration.dart';
import '../macos_launch_agent_configuration_store.dart';

import 'macos_launchctl_service_diagnostic.dart';

/// Compares supported launchctl observations with the managed LaunchAgent.
abstract final class MacOsLaunchctlRegistrationCompatibility {
  /// Native process observations that do not describe the loaded definition.
  static const _runtime_fields = {
    'active count',
    'state',
    'runs',
    'pid',
    'immediate reason',
    'forks',
    'execs',
    'initialized',
    'trampolined',
    'checked allocations',
    'checked allocations reason',
    'checked allocations flags',
    'last exit code',
    'last terminating signal',
  };

  /// Visible defaults of an isolated LaunchAgent on the observed macOS build.
  ///
  /// Defaults that are printed must match. A release reporting different
  /// values may require a new native fixture before it is supported.
  static const _observed_defaults = {
    'minimum runtime': '10',
    'exit timeout': '5',
    'started suspended': '0',
    'proxy started suspended': '0',
    'spawn type': 'daemon (3)',
    'jetsam priority': '40',
    'jetsam memory limit (active)': '(unlimited)',
    'jetsam memory limit (inactive)': '(unlimited)',
    'jetsamproperties category': 'daemon',
    'jetsam thread limit': '32',
    'cpumon': 'default',
    'sanitizer flags': '0x0',
  };

  /// Observed indicators of additional execution or scheduling configuration.
  static const _incompatible_scalars = {
    'run interval',
    'working directory',
    'stdin path',
    'stdout path',
    'stderr path',
    'nice',
  };

  /// Observed containers for additional launchd activation sources.
  static const _activation_blocks = {
    'sockets',
    'endpoints',
    'event triggers',
    'event channels',
  };

  /// Recognized coalition records report runtime state, not configuration.
  static const _coalition_blocks = {'resource coalition', 'jetsam coalition'};
  static const _coalition_fields = {
    'ID',
    'type',
    'state',
    'active count',
    'name',
  };

  /// Top-level observations interpreted as part of the comparisons below.
  static const _configuration_scalars = {
    'path',
    'type',
    'program',
    'properties',
    'domain',
    'asid',
    'umask',
  };
  static const _configuration_blocks = {
    'arguments',
    'environment',
    'default environment',
    'inherited environment',
  };

  /// Known canonical properties and observed incompatible alternatives.
  static const _canonical_properties = {
    'inferred program',
    'runatload',
    'managed LWCR',
    'has LWCR',
  };
  static const _incompatible_properties = {
    'keepalive',
    'start on fs mount',
    'low priority i/o',
  };

  static final _graphical_domain = RegExp(r'^gui/([0-9]+) \[([1-9][0-9]*)\]$');
  static final _octal_mask = RegExp(r'^[0-7]{1,4}$');
  static final _decimal = RegExp(r'^(0|[1-9][0-9]*)$');
  static final _positive_decimal = RegExp(r'^[1-9][0-9]*$');
  static final _environment_key = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$');
  static final _native_ssh_socket = RegExp(
    r'^/var/run/com\.apple\.launchd\.[A-Za-z0-9]+/Listeners$',
  );

  /// Returns true for compatible visible evidence, false for a recognized
  /// difference, or null when the supported observations are insufficient.
  ///
  /// launchctl does not escape argument newlines, so even exact printed
  /// arguments do not attest the underlying argument vector or definition.
  static bool? matches({
    required MacOsLaunchctlServiceDiagnostic diagnostic,
    required int uid,
    required MacOsLaunchAgentConfigurationObservation? configuration,
  }) {
    final expected = configuration?.configuration;
    if (configuration == null ||
        expected == null ||
        !_has_supported_fields(diagnostic) ||
        !_has_consistent_execution_fields(diagnostic)) {
      return null;
    }

    final identity = _matches_identity(diagnostic, configuration.path);
    final checks = [
      identity,
      _matches_domain(diagnostic, uid),
      _matches_mask(diagnostic.scalar('umask')),
      _matches_properties(diagnostic.scalar('properties'), expected),
      _matches_environment(diagnostic),
      _matches_visible_defaults(diagnostic),
    ];

    if (checks.contains(null)) {
      return null;
    }
    return checks.every((comparison) => comparison == true);
  }

  /// Rejects unrecognized names, ambiguous fields and misplaced block forms.
  static bool _has_supported_fields(
    MacOsLaunchctlServiceDiagnostic diagnostic,
  ) {
    if (diagnostic.has_duplicates) {
      return false;
    }

    for (final name in diagnostic.names) {
      if (_configuration_blocks.contains(name) ||
          _activation_blocks.contains(name)) {
        if (diagnostic.block(name) == null) {
          return false;
        }
      } else if (_coalition_blocks.contains(name)) {
        final block = diagnostic.block(name);
        final observed = block == null ? null : _read_entries(block, ' = ');
        if (observed == null ||
            observed.isEmpty ||
            observed.keys.any((key) => !_coalition_fields.contains(key))) {
          return false;
        }
      } else if (!_is_supported_scalar(name, diagnostic.scalar(name))) {
        return false;
      }
    }
    return true;
  }

  /// Accepts only known scalar fields with intact printed values.
  static bool _is_supported_scalar(String name, String? value) {
    if (value == null || value.trim() != value) {
      return false;
    }
    return (_configuration_scalars.contains(name) ||
            _runtime_fields.contains(name) ||
            _observed_defaults.containsKey(name) ||
            _incompatible_scalars.contains(name)) &&
        (value.isNotEmpty || name == 'properties');
  }

  /// Rejects malformed or contradictory process fields in the diagnostic.
  ///
  /// A well-formed transitional state can still describe a compatible
  /// registration, independently of whether it establishes execution.
  static bool _has_consistent_execution_fields(
    MacOsLaunchctlServiceDiagnostic diagnostic,
  ) {
    final state = diagnostic.scalar('state');
    final count = diagnostic.scalar('active count');
    final pid = diagnostic.scalar('pid');
    if (state == null ||
        count == null ||
        !_decimal.hasMatch(count) ||
        int.tryParse(count) == null ||
        (pid != null &&
            (!_decimal.hasMatch(pid) || int.tryParse(pid) == null))) {
      return false;
    }
    return switch (state) {
      'running' => count != '0' && pid != null && pid != '0',
      'not running' => count == '0' && (pid == null || pid == '0'),
      'spawn scheduled' || 'xpcproxy' => true,
      _ => false,
    };
  }

  /// Requires the loaded pathname, type, program and printed argument order.
  static bool? _matches_identity(
    MacOsLaunchctlServiceDiagnostic diagnostic,
    String expected_path,
  ) {
    final path = diagnostic.scalar('path');
    final type = diagnostic.scalar('type');
    final program = diagnostic.scalar('program');
    final arguments = diagnostic.arguments;
    if (path == null ||
        type == null ||
        program == null ||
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
  static bool? _matches_domain(
    MacOsLaunchctlServiceDiagnostic diagnostic,
    int uid,
  ) {
    final domain = _graphical_domain.firstMatch(
      diagnostic.scalar('domain') ?? '',
    );
    final asid = diagnostic.scalar('asid');
    if (domain == null ||
        asid == null ||
        !_positive_decimal.hasMatch(asid) ||
        asid != domain[2]) {
      return null;
    }
    return domain[1] == '$uid';
  }

  /// Compares the explicit native umask, which launchctl renders in octal.
  static bool? _matches_mask(String? mask) {
    if (mask == null || !_octal_mask.hasMatch(mask)) {
      return null;
    }
    return int.parse(mask, radix: 8) ==
        MacOsLaunchAgentConfiguration.creation_mask;
  }

  /// Checks inferred program and login policy, rejecting known restart sources.
  static bool? _matches_properties(
    String? properties,
    MacOsLaunchAgentConfiguration expected,
  ) {
    if (properties == null) {
      return null;
    }

    // The native diagnostic prints an empty property value for a fixture
    // using an explicit Program instead of inferring it from the arguments.
    final values = properties.isEmpty ? <String>[] : properties.split(' | ');
    if (values.toSet().length != values.length ||
        values.any(
          (value) =>
              !_canonical_properties.contains(value) &&
              !_incompatible_properties.contains(value),
        )) {
      return null;
    }
    return !values.any(_incompatible_properties.contains) &&
        values.contains('inferred program') &&
        values.contains('runatload') == expected.start_on_login;
  }

  /// Compares observed job, default and inherited environment configuration.
  static bool? _matches_environment(
    MacOsLaunchctlServiceDiagnostic diagnostic,
  ) {
    final job = _read_environment(diagnostic.block('environment'));
    final defaults = _read_environment(diagnostic.block('default environment'));
    final inherited = _read_environment(
      diagnostic.block('inherited environment') ?? const [],
    );
    if (job == null || defaults == null || inherited == null) {
      return null;
    }

    const expected_job = {
      'OSLogRateLimit': '64',
      'XPC_SERVICE_NAME': MacOsLaunchAgentConfiguration.label,
    };
    const expected_defaults = {'PATH': '/usr/bin:/bin:/usr/sbin:/sbin'};
    if (_differs_from_environment(job, expected_job) ||
        _differs_from_environment(defaults, expected_defaults)) {
      return false;
    }
    if (job.length != expected_job.length ||
        defaults.length != expected_defaults.length) {
      return null;
    }

    // The graphical domain supplied an SSH agent socket independent of
    // the job. A job-level override or any other inherited variable is
    // outside the observed managed execution environment.
    return inherited.entries.every(
      (entry) =>
          entry.key == 'SSH_AUTH_SOCK' &&
          _native_ssh_socket.hasMatch(entry.value),
    );
  }

  /// Reads a visible environment map without merging duplicate keys.
  static Map<String, String>? _read_environment(List<String>? block) {
    final entries = block == null ? null : _read_entries(block, ' => ');
    if (entries == null ||
        entries.keys.any((key) => !_environment_key.hasMatch(key))) {
      return null;
    }
    return entries;
  }

  /// Checks whether observed variables differ from the expected environment.
  static bool _differs_from_environment(
    Map<String, String> observed,
    Map<String, String> expected,
  ) => observed.entries.any((entry) => expected[entry.key] != entry.value);

  /// Keeps direct block entries separate and rejects duplicate or nested keys.
  static Map<String, String>? _read_entries(
    List<String> lines,
    String separator,
  ) {
    final entries = <String, String>{};
    for (final line in lines) {
      final delimiter = line.indexOf(separator);
      if (!line.startsWith('\t\t') || delimiter <= 2) {
        return null;
      }

      final key = line.substring(2, delimiter);
      if (key.trim() != key || entries.containsKey(key)) {
        return null;
      }
      entries[key] = line.substring(delimiter + separator.length);
    }
    return entries;
  }

  /// Rejects visible overrides of known settings and extra activation sources.
  static bool? _matches_visible_defaults(
    MacOsLaunchctlServiceDiagnostic diagnostic,
  ) {
    for (final field in _activation_blocks) {
      final block = diagnostic.block(field);
      if (block != null) {
        return block.any((line) => line.isNotEmpty) ? false : null;
      }
    }
    if (diagnostic.names.any(_incompatible_scalars.contains)) {
      return false;
    }

    return _observed_defaults.entries.every((entry) {
      final observed = diagnostic.scalar(entry.key);
      return observed == null || observed == entry.value;
    });
  }
}
