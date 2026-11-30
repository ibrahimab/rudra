import 'dart:io';

import '../macos_launch_agent_configuration.dart';
import '../macos_launch_agent_configuration_store.dart';

import 'macos_launchctl_registration_compatibility.dart';
import 'macos_launchctl_service_diagnostic.dart';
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

    // Keep block parsing separate from interpretation so nested runtime
    // entries cannot supply top-level service evidence.
    final diagnostic = MacOsLaunchctlServiceDiagnostic.read(
      lines.sublist(1, lines.length - 1),
    );
    if (diagnostic == null) {
      return unknown_registration;
    }

    final execution = _interpret_execution(diagnostic);

    return (
      registered: true,
      running: execution.running,
      pid: execution.pid,
      matches_configuration: execution.consistent
          ? MacOsLaunchctlRegistrationCompatibility.matches(
              diagnostic: diagnostic,
              uid: uid,
              configuration: configuration,
            )
          : null,
    );
  }

  /// Interprets native process execution from the top-level [diagnostic].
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
  /// Transitional observations can be consistent without establishing
  /// running or stopped execution. The caller requires consistent evidence
  /// before comparing the registration with its configuration.
  static ({bool? running, int? pid, bool consistent}) _interpret_execution(
    MacOsLaunchctlServiceDiagnostic diagnostic,
  ) {
    final state = diagnostic.scalar('state');
    final count_text = diagnostic.scalar('active count');
    final active_count = count_text == '0' ? 0 : _interpret_pid(count_text);

    final pid_text = diagnostic.scalar('pid');
    final pid = _interpret_pid(pid_text);

    // A missing PID field differs from a present but ambiguous PID.
    // Duplicate or invalid PID values cannot establish inactivity.
    final has_inactive_pid_evidence =
        !diagnostic.has_field('pid') || pid_text == '0';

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

    final transitional = switch (state) {
      'spawn scheduled' || 'xpcproxy' =>
        active_count != null && (has_inactive_pid_evidence || pid != null),
      _ => false,
    };

    return (
      running: running,
      pid: pid,
      consistent: running != null || transitional,
    );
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

    // Drop the final line terminator while preserving indentation and
    // whitespace within the diagnostic, including printed argument text.
    final lines = output.split('\n');
    if (lines.last.isEmpty) {
      lines.removeLast();
    }
    return lines;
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
