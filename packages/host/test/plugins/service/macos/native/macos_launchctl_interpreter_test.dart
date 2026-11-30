import 'dart:io';

import 'package:rudra_host/src/plugins/service/macos/macos_launch_agent_configuration.dart';
import 'package:rudra_host/src/plugins/service/macos/native/macos_launchctl_interpreter.dart';
import 'package:test/test.dart';

/// Verifies conservative native diagnostic interpretation.
///
/// All native results are synthetic. No operating-system service
/// commands are executed.
void main() {
  const uid = 501;
  const label = MacOsLaunchAgentConfiguration.label;
  const executable = MacOsLaunchAgentConfiguration.executable_path;
  const target = 'gui/$uid/$label';
  const path = '/Users/alice/Library/LaunchAgents/$label.plist';

  const configuration = (
    path: path,
    configuration: MacOsLaunchAgentConfiguration(),
  );

  /// Creates a successful synthetic native result containing [output].
  ProcessResult success(String output) => ProcessResult(123, 0, output, '');

  /// Constructs supported native service diagnostic evidence.
  ///
  /// Optional arguments substitute individual native observations.
  String service_output({
    String state = 'not running',
    String active_count = '0',
    String? pid,
    String configuration_path = path,
    String program = executable,
    String properties = 'inferred program',
    String extra = '',
    String coalition_process_field = '\t\tactive count = 0',
  }) =>
      '''
$target = {
\tactive count = $active_count
\tpath = $configuration_path
\ttype = LaunchAgent
\tstate = $state
\tprogram = $program
\targuments = {
\t\t$executable
\t\thost
\t\tstart
\t\t--foreground
\t}
${pid == null ? '' : '\tpid = $pid'}
\tresource coalition = {
\t\tstate = active
$coalition_process_field
\t}
\tdefault environment = {
\t\tPATH => /usr/bin:/bin:/usr/sbin:/sbin
\t}
\tenvironment = {
\t\tOSLogRateLimit => 64
\t\tXPC_SERVICE_NAME => ${MacOsLaunchAgentConfiguration.label}
\t}
\tdomain = gui/$uid [100021]
\tumask = 7
\tasid = 100021
\tproperties = $properties
$extra
}
''';

  /// Interprets synthetic service [output].
  ///
  /// Uses the canonical manual-start configuration by default.
  MacOsRegistrationEvidenceForTest interpret(String output) =>
      MacOsLaunchctlInterpreter.registration(
        result: success(output),
        uid: uid,
        configuration: configuration,
      );

  group('MacOsLaunchctlInterpreter domain', () {
    test('recognizes the intended graphical domain', () {
      expect(
        MacOsLaunchctlInterpreter.confirms_domain(
          success('gui/$uid = {\n}'),
          uid,
        ),
        isTrue,
      );
    });

    test('rejects unsuccessful domain inspection', () {
      expect(
        MacOsLaunchctlInterpreter.confirms_domain(
          ProcessResult(123, 112, '', 'Domain unavailable'),
          uid,
        ),
        isFalse,
      );
    });

    test('rejects a different graphical domain', () {
      expect(
        MacOsLaunchctlInterpreter.confirms_domain(
          success('gui/502 = {\n}'),
          uid,
        ),
        isFalse,
      );
    });
  });

  group('MacOsLaunchctlInterpreter registration', () {
    test('recognizes a compatible inactive registration', () {
      final observed = interpret(service_output());

      expect(observed.registered, isTrue);
      expect(observed.running, isFalse);
      expect(observed.pid, isNull);
      expect(observed.matches_configuration, isTrue);
    });

    test('recognizes managed execution and its PID', () {
      final observed = interpret(
        service_output(state: 'running', active_count: '1', pid: '1234'),
      );

      expect(observed.registered, isTrue);
      expect(observed.running, isTrue);
      expect(observed.pid, 1234);
      expect(observed.matches_configuration, isTrue);
    });

    test('ignores nested process diagnostic fields', () {
      final observed = interpret(
        service_output(coalition_process_field: '\t\tpid = 9999'),
      );

      expect(observed.running, isFalse);
      expect(observed.pid, isNull);
      expect(observed.matches_configuration, isTrue);
    });

    test('rejects running state without PID evidence', () {
      final observed = interpret(
        service_output(state: 'running', active_count: '1'),
      );

      expect(observed.running, isNull);
      expect(observed.matches_configuration, isNull);
    });

    test('rejects contradictory stopped state and PID evidence', () {
      final observed = interpret(service_output(pid: '1234'));

      expect(observed.running, isNull);
      expect(observed.matches_configuration, isNull);
    });

    test('rejects duplicate execution observations', () {
      final observed = interpret(service_output(extra: '\tstate = running'));

      expect(observed.running, isNull);
      expect(observed.matches_configuration, isNull);
    });

    test('transitional execution state remains unknown', () {
      final observed = interpret(service_output(state: 'spawn scheduled'));

      expect(observed.running, isNull);
      expect(observed.matches_configuration, isTrue);
    });

    test('recognizes the specific native absence diagnostic', () {
      final observed = MacOsLaunchctlInterpreter.registration(
        result: ProcessResult(
          123,
          113,
          '',
          'Bad request.\n'
              'Could not find service "$label" '
              'in domain for user gui: $uid',
        ),
        uid: uid,
        configuration: configuration,
      );

      expect(observed.registered, isFalse);
      expect(observed.running, isFalse);
    });

    test('arbitrary native failure is not absence', () {
      final observed = MacOsLaunchctlInterpreter.registration(
        result: ProcessResult(123, 5, '', 'Input/output error'),
        uid: uid,
        configuration: configuration,
      );

      expect(observed.registered, isNull);
      expect(observed.running, isNull);
    });

    test('service-not-found status alone does not establish absence', () {
      final observed = MacOsLaunchctlInterpreter.registration(
        result: ProcessResult(123, 113, '', 'Unrecognized failure'),
        uid: uid,
        configuration: configuration,
      );

      expect(observed.registered, isNull);
      expect(observed.running, isNull);
    });

    test('absence diagnostic for another label remains unknown', () {
      final observed = MacOsLaunchctlInterpreter.registration(
        result: ProcessResult(
          123,
          113,
          '',
          'Could not find service "unrelated.service" '
              'in domain for user gui: $uid',
        ),
        uid: uid,
        configuration: configuration,
      );

      expect(observed.registered, isNull);
    });

    test('rejects an unrelated registered configuration pathname', () {
      final observed = interpret(
        service_output(configuration_path: '/Users/alice/unrelated.plist'),
      );

      expect(observed.registered, isTrue);
      expect(observed.matches_configuration, isFalse);
    });

    test('rejects incompatible registered executable', () {
      final observed = interpret(service_output(program: '/bin/sh'));

      expect(observed.matches_configuration, isFalse);
    });

    test('rejects incompatible registered arguments', () {
      final output = service_output().replaceFirst(
        '\t\t--foreground',
        '\t\t--unrecognized',
      );

      expect(interpret(output).matches_configuration, isFalse);
    });

    test('rejects automatic restart properties', () {
      final observed = interpret(
        service_output(properties: 'keepalive | inferred program'),
      );

      expect(observed.matches_configuration, isFalse);
    });

    test('rejects stale automatic startup configuration', () {
      final observed = interpret(
        service_output(properties: 'runatload | inferred program'),
      );

      expect(observed.matches_configuration, isFalse);
    });

    test('ignores a property unrelated to the known lifecycle flags', () {
      final observed = interpret(
        service_output(properties: 'inferred program | unknown property'),
      );

      expect(observed.matches_configuration, isTrue);
    });

    test('recognizes matching automatic login startup', () {
      final observed = MacOsLaunchctlInterpreter.registration(
        result: success(
          service_output(
            properties:
                'runatload | inferred program | managed LWCR | has LWCR',
          ),
        ),
        uid: uid,
        configuration: const (
          path: path,
          configuration: MacOsLaunchAgentConfiguration(start_on_login: true),
        ),
      );

      expect(observed.matches_configuration, isTrue);
    });

    test('missing canonical configuration prevents ownership matching', () {
      final observed = MacOsLaunchctlInterpreter.registration(
        result: success(service_output()),
        uid: uid,
        configuration: null,
      );

      expect(observed.registered, isTrue);
      expect(observed.matches_configuration, isNull);
    });
  });

  group('MacOsLaunchctlInterpreter activation policy', () {
    test('recognizes explicit native enablement', () {
      expect(
        MacOsLaunchctlInterpreter.activation_policy(
          success('disabled services = {\n\t"$label" => enabled\n}'),
          default_enabled: null,
        ),
        isTrue,
      );
    });

    test('recognizes explicit native disablement', () {
      expect(
        MacOsLaunchctlInterpreter.activation_policy(
          success('disabled services = {\n\t"$label" => disabled\n}'),
          default_enabled: true,
        ),
        isFalse,
      );
    });

    test('recognizes historical native boolean overrides', () {
      for (final value in ['true', 'false']) {
        expect(
          MacOsLaunchctlInterpreter.activation_policy(
            success('disabled services = {\n\t"$label" => $value\n}'),
            default_enabled: true,
          ),
          value == 'false',
        );
      }
    });

    test('uses the known default only for a recognized override map', () {
      expect(
        MacOsLaunchctlInterpreter.activation_policy(
          success(
            'disabled services = {\n'
            '\t"$label.unrelated" => disabled\n'
            '}',
          ),
          default_enabled: true,
        ),
        isTrue,
      );
    });

    test('missing override without known default remains unknown', () {
      expect(
        MacOsLaunchctlInterpreter.activation_policy(
          success('disabled services = {\n}'),
          default_enabled: null,
        ),
        isNull,
      );
    });

    test('rejects malformed or incomplete override output', () {
      for (final output in [
        '',
        'disabled services = {',
        'disabled services = {\n\t"$label" => unexpected\n}',
        'disabled services = {\n'
            '\t"$label" => enabled\n'
            '\t"$label" => disabled\n'
            '}',
      ]) {
        expect(
          MacOsLaunchctlInterpreter.activation_policy(
            success(output),
            default_enabled: true,
          ),
          isNull,
        );
      }
    });

    test('unsuccessful policy inspection remains unknown', () {
      expect(
        MacOsLaunchctlInterpreter.activation_policy(
          ProcessResult(123, 1, '', 'Permission denied'),
          default_enabled: true,
        ),
        isNull,
      );
    });
  });
}

/// Native registration evidence consumed by interpreter assertions.
typedef MacOsRegistrationEvidenceForTest = ({
  bool? registered,
  bool? running,
  int? pid,
  bool? matches_configuration,
});
