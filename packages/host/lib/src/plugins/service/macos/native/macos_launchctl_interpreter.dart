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
    return _has_diagnostic_boundaries(_successful_lines(result), 'gui/$uid');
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
    // Native absence requires its specific diagnostic representation.
    // An unsuccessful command alone cannot establish unregistration.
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

    if (lines == null || !_has_diagnostic_boundaries(lines, target)) {
      return unknown_registration;
    }

    // The recognized outer boundaries establish registration.
    // Interpreting its internal properties is a separate responsibility.
    final body = lines
        .sublist(1, lines.length - 1)
        .where((line) => line.trim().isNotEmpty)
        .toList();

    final indentation = _resolve_indentation(body);

    if (indentation == null) {
      return (
        registered: true,
        running: null,
        pid: null,
        matches_configuration: null,
      );
    }

    final fields = _read_fields(body, indentation);

    final execution = _interpret_execution(fields);

    return (
      registered: true,
      running: execution.running,
      pid: execution.pid,
      matches_configuration: _matches_configuration(
        fields: fields,
        body: body,
        indentation: indentation,
        configuration: configuration,
      ),
    );
  }

  /// Resolves the supported top-level indentation of a native [body].
  ///
  /// Recognizes either one tab or four spaces.
  ///
  /// Returns null when no fields exist or the diagnostic indentation
  /// is unsupported.
  ///
  /// Native diagnostic formatting is not a stable API. Unsupported
  /// formatting must not authorize interpretation of nested fields
  /// as service-level observations.
  static String? _resolve_indentation(List<String> body) {
    if (body.isEmpty) {
      return null;
    }

    final indentation = RegExp(r'^[ \t]+').stringMatch(body.first);

    if (indentation == '\t' || indentation == '    ') {
      return indentation;
    }

    return null;
  }

  /// Interprets native process execution from top-level service [fields].
  ///
  /// A running process requires consistent running state, positive
  /// active count and a valid positive native PID.
  ///
  /// An inactive process requires the recognized inactive state,
  /// zero active count and either absent or explicitly zero PID
  /// evidence.
  ///
  /// Transitional states, duplicate observations and contradictory
  /// evidence remain unknown.
  ///
  /// Returns the interpreted execution condition and any recognized
  /// process identifier.
  static ({bool? running, int? pid}) _interpret_execution(
    Map<String, List<String>> fields,
  ) {
    final state = _field(fields, 'state');
    final active_count = int.tryParse(_field(fields, 'active count') ?? '');

    final pid_text = _field(fields, 'pid');
    final pid = _interpret_pid(pid_text);

    // A missing PID field differs from a present but ambiguous PID.
    // Duplicate or invalid PID values cannot establish inactivity.
    final has_inactive_pid_evidence =
        !fields.containsKey('pid') || pid_text == '0';

    final has_running_process =
        pid != null && active_count != null && active_count > 0;

    final has_stopped_process = active_count == 0 && has_inactive_pid_evidence;

    // Native state alone is insufficient. Require agreement with
    // the independently reported active count and PID evidence.
    final running = switch (state) {
      'running' when has_running_process => true,
      'not running' when has_stopped_process => false,
      _ => null,
    };

    return (running: running, pid: pid);
  }

  /// Interprets the native process identifier represented by [value].
  ///
  /// Returns a positive decimal PID when the representation can
  /// be recognized and converted to a Dart integer.
  ///
  /// Missing, malformed, zero and unrepresentable values return null.
  static int? _interpret_pid(String? value) {
    if (value == null || !_pid_pattern.hasMatch(value)) {
      return null;
    }

    return int.tryParse(value);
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
        !_has_diagnostic_boundaries(lines, 'disabled services')) {
      return null;
    }

    final seen = <String>{};

    bool? managed_policy;

    for (final line in lines.sublist(1, lines.length - 1)) {
      if (line.trim().isEmpty) {
        continue;
      }

      final entry = _override_pattern.firstMatch(line);

      // The complete override map must be recognizable before an
      // absent managed override can authorize default enablement.
      if (entry == null) {
        return null;
      }

      final label = entry.group(1)!;

      // Duplicate labels make the native policy representation
      // ambiguous, even when the duplicated label is unrelated.
      if (!seen.add(label)) {
        return null;
      }

      // Only an exact label match describes Rudra's activation policy.
      if (label != MacOsLaunchAgentConfiguration.label) {
        continue;
      }

      // Historical boolean values describe disablement, whereas
      // descriptive values express the activation policy directly.
      managed_policy = switch (entry.group(2)) {
        'enabled' || 'false' => true,
        'disabled' || 'true' => false,
        _ => null,
      };
    }

    // Default enablement is meaningful only after the entire supported
    // override representation has been inspected successfully.
    return managed_policy ?? default_enabled;
  }

  /// Recognizes a specific service absence diagnostic for [uid].
  ///
  /// Requires the expected native exit status, service label and
  /// managed identity. Arbitrary command failures are not absence.
  static bool _confirms_absence(ProcessResult result, int uid) {
    // Native exit status 113 is meaningful only in combination with
    // a recognized textual absence diagnostic for the intended service.
    // Other failures must remain unknown.
    if (result.exitCode != _service_not_found ||
        result.stdout is! String ||
        result.stderr is! String) {
      return false;
    }

    // Supported native representations may present diagnostics through
    // either output stream. Compare their complete nonempty content
    // instead of searching for an isolated service-not-found substring.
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

  /// Returns textual diagnostic lines from a successful native [result].
  ///
  /// Requires successful command execution and textual standard
  /// output without accompanying standard error diagnostics.
  ///
  /// Returns null when the native result cannot safely be interpreted
  /// as a supported successful diagnostic representation.
  ///
  /// Does not interpret the meaning of the returned diagnostic lines.
  static List<String>? _successful_lines(ProcessResult result) {
    if (result.exitCode != 0) {
      return null;
    }

    final output = result.stdout;
    final diagnostics = result.stderr;

    // Native process execution can return non-text representations
    // depending on its configured output encoding.
    if (output is! String || diagnostics is! String) {
      return null;
    }

    // Unexpected diagnostics prevent positive interpretation, even
    // when the native command reports a successful exit status.
    if (diagnostics.trim().isNotEmpty) {
      return null;
    }

    return output.trim().split('\n');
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

      // Additional leading indentation identifies nested diagnostic
      // properties. These must not be interpreted as top-level fields.
      if (!_is_top_level_content(content)) {
        continue;
      }

      final separator = content.indexOf(' = ');

      if (separator <= 0) {
        continue;
      }

      final name = content.substring(0, separator);
      final value = content.substring(separator + 3).trim();

      // Preserve every occurrence rather than silently adopting the
      // first or last value of a duplicated native field.
      fields.putIfAbsent(name, () => []).add(value);
    }

    return fields;
  }

  /// Determines whether [content] represents a nonempty top-level field
  /// after the recognized diagnostic indentation has been removed.
  ///
  /// Additional whitespace identifies nested diagnostic content rather
  /// than a service-level field.
  ///
  /// Returns false for empty or additionally indented content.
  static bool _is_top_level_content(String content) {
    return content.isNotEmpty &&
        !content.startsWith(' ') &&
        !content.startsWith('\t');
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

    // Require exactly one argument-list opening. Multiple openings
    // prevent identifying an unambiguous native argument sequence.
    final positions = <int>[
      for (var index = 0; index < body.length; index++)
        if (body[index] == opening) index,
    ];

    if (positions.length != 1) {
      return null;
    }

    final values = <String>[];

    // Argument values occupy one additional diagnostic indentation
    // level relative to the surrounding service properties.
    final argument_indentation = '$indentation$indentation';

    for (var index = positions.single + 1; index < body.length; index++) {
      final line = body[index];

      // The argument list must close at the surrounding field indentation.
      // Only then has the complete supported sequence been observed.
      if (line == '$indentation}') {
        return List<String>.unmodifiable(values);
      }

      if (!line.startsWith(argument_indentation)) {
        return null;
      }

      final value = line.substring(argument_indentation.length);

      // Preserve argument values exactly, including internal spaces.
      // Do not normalize unexpected leading or trailing whitespace
      // into an apparently compatible executable argument.
      if (value.isEmpty || value.trim() != value) {
        return null;
      }

      values.add(value);
    }

    // Reaching the end without the closing boundary leaves the
    // native argument representation incomplete.
    return null;
  }

  /// Compares observed registration evidence with [configuration].
  ///
  /// [fields], [body] and [indentation] describe the recognized
  /// native service diagnostic representation.
  ///
  /// Returns true when every required supported comparison confirms
  /// compatible native registration.
  ///
  /// Returns false for explicitly incompatible evidence and null
  /// when required observations cannot be established.
  ///
  /// This comparison does not reconstruct the complete loaded native
  /// definition or establish protection against deliberate service
  /// replacement by the managed operating-system user.
  static bool? _matches_configuration({
    required Map<String, List<String>> fields,
    required List<String> body,
    required String indentation,
    required MacOsLaunchAgentConfigurationObservation? configuration,
  }) {
    final expected = configuration?.configuration;

    // Without a recognized on-disk definition, native registration
    // under the expected label cannot establish managed ownership.
    if (configuration == null || expected == null) {
      return null;
    }

    final path = _field(fields, 'path');
    final type = _field(fields, 'type');
    final program = _field(fields, 'program');
    final properties = _field(fields, 'properties');

    final arguments = _arguments(body, indentation);

    // Every required diagnostic property must be independently
    // recognizable before a loaded definition can be compared.
    if (!_has_complete_configuration_evidence(
      path: path,
      type: type,
      program: program,
      properties: properties,
      arguments: arguments,
      argument_field_count: fields['arguments']?.length,
    )) {
      return null;
    }

    if (!_matches_registration_identity(
      expected_path: configuration.path,
      observed_path: path!,
      observed_type: type!,
      observed_program: program!,
    )) {
      return false;
    }

    if (!_matches_program_arguments(arguments!)) {
      return false;
    }

    return _matches_activation_properties(
      properties: properties!,
      expected: expected,
    );
  }

  /// Determines whether all required configuration observations exist.
  ///
  /// [path], [type] and [program] identify the loaded definition.
  ///
  /// [properties] describes the native service activation properties.
  /// [arguments] retains the recognized complete argument sequence.
  ///
  /// [argument_field_count] must establish exactly one top-level
  /// arguments field.
  ///
  /// Missing or ambiguous evidence prevents configuration comparison.
  static bool _has_complete_configuration_evidence({
    required String? path,
    required String? type,
    required String? program,
    required String? properties,
    required List<String>? arguments,
    required int? argument_field_count,
  }) {
    return path != null &&
        type != null &&
        program != null &&
        properties != null &&
        arguments != null &&
        argument_field_count == 1;
  }

  /// Determines whether the observed native registration identifies
  /// the expected Rudra LaunchAgent.
  ///
  /// [expected_path] identifies the canonical on-disk definition.
  ///
  /// [observed_path], [observed_type] and [observed_program]
  /// describe the loaded native service.
  ///
  /// Returns true only when the configuration pathname, service type
  /// and production executable all agree.
  static bool _matches_registration_identity({
    required String expected_path,
    required String observed_path,
    required String observed_type,
    required String observed_program,
  }) {
    return observed_path == expected_path &&
        observed_type == _service_type &&
        observed_program == MacOsLaunchAgentConfiguration.executable_path;
  }

  /// Compares the complete native [arguments] sequence with the
  /// canonical managed foreground host invocation.
  ///
  /// Argument ordering, argument count and argument values must
  /// agree exactly.
  ///
  /// Additional arguments must not be silently adopted because they
  /// could alter host execution behavior.
  static bool _matches_program_arguments(List<String> arguments) {
    const expected_arguments = [
      MacOsLaunchAgentConfiguration.executable_path,
      'host',
      'start',
      '--foreground',
    ];

    if (arguments.length != expected_arguments.length) {
      return false;
    }

    for (var index = 0; index < arguments.length; index++) {
      if (arguments[index] != expected_arguments[index]) {
        return false;
      }
    }

    return true;
  }

  /// Compares native activation [properties] with the [expected]
  /// canonical service configuration.
  ///
  /// Automatic restart is incompatible with the current service policy.
  ///
  /// RunAtLoad must agree with the configured automatic login startup
  /// policy.
  ///
  /// Explicit incompatibility returns false. Duplicate or unsupported
  /// native properties return null because their meaning cannot be
  /// established reliably.
  ///
  /// Returns true when all recognized properties are compatible.
  static bool? _matches_activation_properties({
    required String properties,
    required MacOsLaunchAgentConfiguration expected,
  }) {
    final observed_properties = properties
        .split('|')
        .map((property) => property.trim())
        .toList();

    // Automatic restart has deliberately not been enabled in Rudra.
    if (observed_properties.contains('keepalive')) {
      return false;
    }

    // RunAtLoad belongs to the loaded native definition and can differ
    // from the property list currently present on disk.
    final observed_start_on_login = observed_properties.contains('runatload');

    if (observed_start_on_login != expected.start_on_login) {
      return false;
    }

    if (observed_properties.toSet().length != observed_properties.length) {
      return null;
    }

    // Unknown properties may affect native lifecycle behavior.
    // Do not interpret them as compatible merely because the
    // recognized activation properties agree.
    if (observed_properties.any(
      (property) => !_supported_properties.contains(property),
    )) {
      return null;
    }

    return true;
  }

  /// Determines whether [lines] describe a supported native diagnostic
  /// block identified by [name].
  ///
  /// Requires an explicitly recognized opening boundary and a closing
  /// boundary surrounding the diagnostic representation.
  ///
  /// Returns false for absent, incomplete or unexpected output.
  ///
  /// This checks the outer diagnostic boundaries only. It does not
  /// establish the validity of the enclosed native observations.
  static bool _has_diagnostic_boundaries(List<String>? lines, String name) {
    return lines != null &&
        lines.length >= 2 &&
        lines.first == '$name = {' &&
        lines.last == '}';
  }
}
