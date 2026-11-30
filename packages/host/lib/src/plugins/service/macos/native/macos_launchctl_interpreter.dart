import 'dart:io';

import '../macos_launch_agent_configuration.dart';
import '../macos_launch_agent_configuration_store.dart';

import 'macos_registration_evidence.dart';

/// Interprets explicitly supported launchctl diagnostic representations.
///
/// Native diagnostic output is not a stable programmatic API.
/// Unsupported, incomplete and contradictory observations remain
/// unknown rather than authorizing native mutations.
///
/// This capability performs no native operations.
///
/// Example:
/// ```dart
/// final evidence = MacOsLaunchctlInterpreter.registration(
///   result: result,
///   uid: 501,
///   configuration: configuration,
/// );
///
/// print(evidence.running);
/// ```
abstract final class MacOsLaunchctlInterpreter {
  /// Recognized launchctl service-not-found exit status.
  ///
  /// The status alone is insufficient to establish absence.
  static const _service_not_found = 113;

  /// Supported native service registration type.
  static const _service_type = 'LaunchAgent';

  /// Recognized registration properties for canonical Rudra definitions.
  ///
  /// Unsupported properties prevent positive configuration matching.
  static const _supported_properties = {
    'inferred program',
    'runatload',
    'managed LWCR',
    'has LWCR',
  };

  /// Unknown registration and process execution evidence.
  static const MacOsRegistrationEvidence unknown_registration = (
    registered: null,
    running: null,
    pid: null,
    matches_configuration: null,
  );

  /// Recognizes one complete activation override entry.
  ///
  /// Supports both older boolean and newer descriptive representations.
  static final _override_pattern = RegExp(
    r'^\s*"([^"]+)"\s*=>\s*(enabled|disabled|true|false),?\s*$',
  );

  /// Recognizes positive decimal native process identifiers.
  static final _pid_pattern = RegExp(r'^[1-9][0-9]*$');

  /// Confirms recognizable successful graphical domain observation.
  ///
  /// [result] is the original domain inspection result.
  /// [uid] identifies the expected graphical login domain.
  ///
  /// An unsuccessful or unrecognized result returns false.
  /// This does not establish domain absence.
  static bool confirms_domain(ProcessResult result, int uid) {
    final lines = _successful_lines(result);

    return lines != null &&
        lines.length >= 2 &&
        lines.first == 'gui/$uid = {' &&
        lines.last == '}';
  }

  /// Interprets the native service [result] for [uid].
  ///
  /// [configuration] supplies the recognized on-disk definition and
  /// expected native configuration pathname when available.
  ///
  /// The caller must previously confirm the graphical login domain.
  ///
  /// Registration identity, process execution and configuration
  /// matching are established independently.
  static MacOsRegistrationEvidence registration({
    required ProcessResult result,
    required int uid,
    required MacOsLaunchAgentConfigurationObservation? configuration,
  }) {
    if (_confirms_absence(result, uid)) {
      return (
        registered: false,
        running: false,
        pid: null,
        matches_configuration: null,
      );
    }

    final lines = _successful_lines(result);

    final target = 'gui/$uid/${MacOsLaunchAgentConfiguration.label}';

    if (lines == null ||
        lines.length < 2 ||
        lines.first != '$target = {' ||
        lines.last != '}') {
      return unknown_registration;
    }

    final body = lines
        .sublist(1, lines.length - 1)
        .where((line) => line.trim().isNotEmpty)
        .toList();

    if (body.isEmpty) {
      return (
        registered: true,
        running: null,
        pid: null,
        matches_configuration: null,
      );
    }

    final indentation = RegExp(r'^[ \t]+').stringMatch(body.first);

    if (indentation != '\t' && indentation != '    ') {
      return (
        registered: true,
        running: null,
        pid: null,
        matches_configuration: null,
      );
    }

    final fields = _read_fields(body, indentation!);

    final state = _field(fields, 'state');
    final active_count = _field(fields, 'active count');

    final pid_values = fields['pid'];
    final pid_text = _field(fields, 'pid');

    final pid = pid_text != null && _pid_pattern.hasMatch(pid_text)
        ? int.tryParse(pid_text)
        : null;

    final active = int.tryParse(active_count ?? '');

    // Require agreement between independently presented execution
    // properties. Transitional states and contradictory PID evidence
    // do not establish inactivity.
    final running = switch (state) {
      'running' when pid != null && active != null && active > 0 => true,
      'not running'
          when active == 0 && (pid_values == null || pid_text == '0') =>
        false,
      _ => null,
    };

    return (
      registered: true,
      running: running,
      pid: pid,
      matches_configuration: _matches_configuration(
        fields: fields,
        body: body,
        indentation: indentation,
        configuration: configuration,
      ),
    );
  }

  /// Interprets native activation overrides from [result].
  ///
  /// [default_enabled] supplies the known default policy of a
  /// recognized canonical service definition.
  ///
  /// Returns null for unsuccessful, incomplete, duplicate or
  /// unrecognized diagnostic representations.
  ///
  /// A missing override establishes the supplied default only
  /// after the complete supported representation is recognized.
  static bool? activation_policy(
    ProcessResult result, {
    required bool? default_enabled,
  }) {
    final lines = _successful_lines(result);

    if (lines == null ||
        lines.length < 2 ||
        lines.first != 'disabled services = {' ||
        lines.last != '}') {
      return null;
    }

    final seen = <String>{};

    bool? managed_policy;

    for (final line in lines.sublist(1, lines.length - 1)) {
      if (line.trim().isEmpty) {
        continue;
      }

      final entry = _override_pattern.firstMatch(line);

      if (entry == null || !seen.add(entry.group(1)!)) {
        return null;
      }

      if (entry.group(1) != MacOsLaunchAgentConfiguration.label) {
        continue;
      }

      managed_policy = switch (entry.group(2)) {
        'enabled' || 'false' => true,
        'disabled' || 'true' => false,
        _ => null,
      };
    }

    return managed_policy ?? default_enabled;
  }

  /// Recognizes a specific service absence diagnostic for [uid].
  ///
  /// Requires the expected native exit status, service label and
  /// managed identity. Arbitrary command failures are not absence.
  static bool _confirms_absence(ProcessResult result, int uid) {
    if (result.exitCode != _service_not_found ||
        result.stdout is! String ||
        result.stderr is! String) {
      return false;
    }

    final diagnostic = [
      (result.stdout as String).trim(),
      (result.stderr as String).trim(),
    ].where((part) => part.isNotEmpty).join('\n');

    const label = MacOsLaunchAgentConfiguration.label;

    final expected = [
      'Could not find service "$label" in domain for user gui: $uid',
      'Could not find service "$label" in domain for uid: $uid',
    ];

    return expected.any(
      (message) =>
          diagnostic == message || diagnostic == 'Bad request.\n$message',
    );
  }

  /// Returns lines from a successful textual native [result].
  ///
  /// Unexpected stderr output or a non-text representation prevents
  /// positive interpretation.
  static List<String>? _successful_lines(ProcessResult result) {
    if (result.exitCode != 0 ||
        result.stdout is! String ||
        result.stderr is! String ||
        (result.stderr as String).trim().isNotEmpty) {
      return null;
    }

    return (result.stdout as String).trim().split('\n');
  }

  /// Extracts top-level fields from a native service [body].
  ///
  /// [indentation] identifies the observed top-level indentation.
  ///
  /// Nested resource coalition and environment fields must not be
  /// confused with the service's own state, PID or properties.
  ///
  /// Retains duplicate values so callers can reject ambiguity.
  static Map<String, List<String>> _read_fields(
    List<String> body,
    String indentation,
  ) {
    final fields = <String, List<String>>{};

    for (final line in body) {
      if (!line.startsWith(indentation)) {
        continue;
      }

      final content = line.substring(indentation.length);

      if (content.isEmpty ||
          content.startsWith(' ') ||
          content.startsWith('\t')) {
        continue;
      }

      final separator = content.indexOf(' = ');

      if (separator <= 0) {
        continue;
      }

      final name = content.substring(0, separator);
      final value = content.substring(separator + 3).trim();

      fields.putIfAbsent(name, () => []).add(value);
    }

    return fields;
  }

  /// Returns the single observed [name] value from [fields].
  ///
  /// Missing and duplicate observations return null.
  static String? _field(Map<String, List<String>> fields, String name) {
    final values = fields[name];

    return values != null && values.length == 1 ? values.single : null;
  }

  /// Recognizes the complete native argument list within [body].
  ///
  /// [indentation] identifies the top-level service fields.
  ///
  /// Returns null for missing or ambiguous argument boundaries.
  static List<String>? _arguments(List<String> body, String indentation) {
    final opening = '${indentation}arguments = {';

    final positions = <int>[
      for (var index = 0; index < body.length; index++)
        if (body[index] == opening) index,
    ];

    if (positions.length != 1) {
      return null;
    }

    final values = <String>[];
    final argument_indentation = '$indentation$indentation';

    for (var index = positions.single + 1; index < body.length; index++) {
      final line = body[index];

      if (line == '$indentation}') {
        return List<String>.unmodifiable(values);
      }

      if (!line.startsWith(argument_indentation)) {
        return null;
      }

      final value = line.substring(argument_indentation.length);

      if (value.isEmpty || value.trim() != value) {
        return null;
      }

      values.add(value);
    }

    return null;
  }

  /// Compares observed registration evidence with [configuration].
  ///
  /// [fields], [body] and [indentation] describe the recognized
  /// native service diagnostic representation.
  ///
  /// Returns true only for compatible path, type, executable,
  /// argument and supported activation property evidence.
  ///
  /// Explicit incompatibility returns false. Missing or unsupported
  /// evidence returns null.
  ///
  /// This comparison is not protection against deliberate service
  /// replacement by the managed operating-system user.
  static bool? _matches_configuration({
    required Map<String, List<String>> fields,
    required List<String> body,
    required String indentation,
    required MacOsLaunchAgentConfigurationObservation? configuration,
  }) {
    final expected = configuration?.configuration;

    if (configuration == null || expected == null) {
      return null;
    }

    final path = _field(fields, 'path');
    final type = _field(fields, 'type');
    final program = _field(fields, 'program');
    final properties = _field(fields, 'properties');

    final arguments = _arguments(body, indentation);

    if (path == null ||
        type == null ||
        program == null ||
        properties == null ||
        arguments == null ||
        fields['arguments']?.length != 1) {
      return null;
    }

    const executable = MacOsLaunchAgentConfiguration.executable_path;

    const expected_arguments = [executable, 'host', 'start', '--foreground'];

    if (path != configuration.path ||
        type != _service_type ||
        program != executable ||
        arguments.length != expected_arguments.length) {
      return false;
    }

    for (var index = 0; index < arguments.length; index++) {
      if (arguments[index] != expected_arguments[index]) {
        return false;
      }
    }

    final observed_properties = properties
        .split('|')
        .map((property) => property.trim())
        .toList();

    // A loaded definition requesting automatic restart must never
    // be adopted as the canonical Rudra service.
    if (observed_properties.contains('keepalive') ||
        observed_properties.contains('runatload') != expected.start_on_login) {
      return false;
    }

    if (observed_properties.toSet().length != observed_properties.length ||
        observed_properties.any(
          (property) => !_supported_properties.contains(property),
        )) {
      return null;
    }

    return true;
  }
}
