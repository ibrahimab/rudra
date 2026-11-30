import 'dart:io';

import 'package:rudra_host/src/plugins/service/macos/macos_launch_agent_configuration.dart';
import 'package:rudra_host/src/plugins/service/macos/native/macos_launchctl_interpreter.dart';
import 'package:rudra_host/src/plugins/service/macos/native/macos_registration_evidence.dart';
import 'package:test/test.dart';

const _uid = 501;
const _label = MacOsLaunchAgentConfiguration.label;
const _executable = MacOsLaunchAgentConfiguration.executable_path;
const _configuration_path = '/Users/tester/Library/LaunchAgents/$_label.plist';

/// The observed manual launchctl fixture, with Rudra identities substituted.
const _manual =
    '''
gui/$_uid/$_label = {
\tactive count = 0
\tpath = $_configuration_path
\ttype = LaunchAgent
\tstate = not running

\tprogram = $_executable
\targuments = {
\t\t$_executable
\t\thost
\t\tstart
\t\t--foreground
\t}

\tinherited environment = {
\t\tSSH_AUTH_SOCK => /var/run/com.apple.launchd.ABC123/Listeners
\t}

\tdefault environment = {
\t\tPATH => /usr/bin:/bin:/usr/sbin:/sbin
\t}

\tenvironment = {
\t\tOSLogRateLimit => 64
\t\tXPC_SERVICE_NAME => $_label
\t}

\tdomain = gui/$_uid [100021]
\tumask = 7
\tasid = 100021
\tminimum runtime = 10
\texit timeout = 5
\truns = 0
\tlast exit code = (never exited)

\tspawn type = daemon (3)
\tjetsam priority = 40
\tjetsam memory limit (active) = (unlimited)
\tjetsam memory limit (inactive) = (unlimited)
\tjetsamproperties category = daemon
\tjetsam thread limit = 32
\tcpumon = default
\tsanitizer flags = 0x0

\tproperties = inferred program
}
''';

/// Interprets an isolated diagnostic with the corresponding on-disk policy.
MacOsRegistrationEvidence _interpret(String output, {bool automatic = false}) =>
    MacOsLaunchctlInterpreter.registration(
      result: ProcessResult(123, 0, output, ''),
      uid: _uid,
      configuration: (
        path: _configuration_path,
        configuration: MacOsLaunchAgentConfiguration(start_on_login: automatic),
      ),
    );

/// Adds complete top-level observations to the fixture body.
String _with_fields(String fields) =>
    _manual.replaceFirst('\tproperties =', '$fields\n\tproperties =');

/// Checks complete, interrupted and incompatible native diagnostic fixtures.
void main() {
  test('matches the observed manual LaunchAgent representation', () {
    final observed = _interpret(_manual);
    expect(observed.registered, isTrue);
    expect(observed.running, isFalse);
    expect(observed.matches_configuration, isTrue);
  });

  for (final (name, output) in [
    (
      'different default PATH',
      _manual.replaceFirst('/usr/bin:/bin:/usr/sbin:/sbin', '/usr/bin:/bin'),
    ),
    (
      'different inherited SSH agent and an unrelated session variable',
      _manual.replaceFirst(
        'SSH_AUTH_SOCK => /var/run/com.apple.launchd.ABC123/Listeners',
        'SSH_AUTH_SOCK => /private/tmp/ssh-fixture/agent.5\n'
            '\t\tSESSION_EXTRA => user-specific',
      ),
    ),
    (
      'no default environment block',
      _manual.replaceFirst(
        '\tdefault environment = {\n'
            '\t\tPATH => /usr/bin:/bin:/usr/sbin:/sbin\n\t}\n',
        '',
      ),
    ),
    (
      'different and repeated launchd logging values',
      _manual.replaceFirst(
        'OSLogRateLimit => 64',
        'OSLogRateLimit => 64\n\t\tOSLogRateLimit => platform-specific',
      ),
    ),
    ('no logging rate', _manual.replaceFirst('\t\tOSLogRateLimit => 64\n', '')),
    (
      'different native resource management settings',
      _manual
          .replaceFirst('jetsam priority = 40', 'jetsam priority = 30')
          .replaceFirst(
            'jetsam memory limit (active) = (unlimited)',
            'jetsam memory limit (active) = 256',
          )
          .replaceFirst(
            'jetsam memory limit (inactive) = (unlimited)',
            'jetsam memory limit (inactive) = 128',
          )
          .replaceFirst(
            'jetsamproperties category = daemon',
            'jetsamproperties category = utility',
          )
          .replaceFirst('jetsam thread limit = 32', 'jetsam thread limit = 64')
          .replaceFirst('cpumon = default', 'cpumon = custom')
          .replaceFirst('sanitizer flags = 0x0', 'sanitizer flags = 0x1'),
    ),
    (
      'different timing and an unfamiliar spawn profile',
      _manual
          .replaceFirst('minimum runtime = 10', 'minimum runtime = 71')
          .replaceFirst('exit timeout = 5', 'exit timeout = 17')
          .replaceFirst('spawn type = daemon (3)', 'spawn type = new (9)'),
    ),
    (
      'new and repeated unrelated fields with a nested lookalike',
      _with_fields('''
\tNative Counter.v2 = 4
\tNative Counter.v2 = 7
\tresource coalition = {
\t\tumask = 77
\t\tfuture counters = {
\t\t\tcounter = 1
\t\t\tcounter = 2
\t\t\tbare observation
\t\t}
\t}'''),
    ),
    (
      'unfamiliar default environment entry',
      _manual.replaceFirst(
        '\t\tPATH',
        '\t\tUNREVIEWED_SETTING => value\n\t\tPATH',
      ),
    ),
    (
      'explicit resource tuning',
      _with_fields('''
\tnice = 1
\tresource limits = {
\t\tmaxfiles (soft) => 128
\t}''').replaceFirst(
        'properties = inferred program',
        'properties = low priority i/o | inferred program',
      ),
    ),
  ]) {
    test('$name preserves registration compatibility', () {
      expect(_interpret(output).matches_configuration, isTrue);
    });
  }

  test('matches the observed running automatic LaunchAgent', () {
    final output = _manual
        .replaceFirst('state = not running', 'state = running')
        .replaceFirst('active count = 0', 'active count = 1')
        .replaceFirst(
          'properties = inferred program',
          'properties = runatload | inferred program',
        )
        .replaceFirst('\truns = 0\n', '''
\truns = 1
\tpid = 1234
\timmediate reason = speculative
\tforks = 0
\texecs = 1
\tinitialized = 1
\ttrampolined = 1
\tstarted suspended = 0
\tproxy started suspended = 0
\tchecked allocations = 0 (queried = 1)
\tchecked allocations reason = no host
\tchecked allocations flags = 0x0
''');
    final observed = _interpret(output, automatic: true);
    expect(observed.registered, isTrue);
    expect(observed.running, isTrue);
    expect(observed.pid, 1234);
    expect(observed.matches_configuration, isTrue);

    final with_start_history = _interpret(
      output.replaceFirst('started suspended = 0', 'started suspended = 1'),
      automatic: true,
    );
    expect(with_start_history.running, isTrue);
    expect(with_start_history.matches_configuration, isTrue);
  });

  test('matches stopped automatic startup after native SIGTERM', () {
    final output = _manual
        .replaceFirst(
          'properties = inferred program',
          'properties = runatload | inferred program',
        )
        .replaceFirst('runs = 0', 'runs = 1')
        .replaceFirst(
          'last exit code = (never exited)',
          'last terminating signal = Terminated: 15',
        )
        .replaceFirst('\tspawn type', '''
\tresource coalition = {
\t\tID = 73918
\t\ttype = resource
\t\tstate = active
\t\tactive count = 1
\t\tname = $_label
\t}

\tjetsam coalition = {
\t\tID = 73919
\t\ttype = jetsam
\t\tstate = active
\t\tactive count = 1
\t\tname = $_label
\t}

\tspawn type''');
    final observed = _interpret(output, automatic: true);
    expect(observed.registered, isTrue);
    expect(observed.running, isFalse);
    expect(observed.matches_configuration, isTrue);
  });

  for (final (name, output) in [
    ('early outer close', _manual.replaceFirst('\tumask', '}\n\tumask')),
    (
      'unclosed arguments',
      _manual.replaceFirst('\t\t--foreground\n\t}', '\t\t--foreground'),
    ),
    ('indentation jump', _manual.replaceFirst('\t\thost', '\t\t\thost')),
    ('loose nested content', _with_fields('\t\tpid = 1')),
    (
      'malformed endpoint body',
      _with_fields('\tendpoints = {\n\t\tmissing marker\n\t}'),
    ),
    (
      'duplicate nested activation field',
      _with_fields(
        '\tevent triggers = {\n\t\t"fixture" => {\n'
        '\t\t\tkeepalive = 0\n\t\t\tkeepalive = 1\n\t\t}\n\t}',
      ),
    ),
    ('missing mask', _manual.replaceFirst('\tumask = 7\n', '')),
    ('non-octal mask', _manual.replaceFirst('umask = 7', 'umask = 8')),
    (
      'missing arguments',
      _manual.replaceFirst(
        '\targuments = {\n\t\t$_executable\n\t\thost\n\t\tstart\n\t\t--foreground\n\t}\n',
        '',
      ),
    ),
    (
      'scalar arguments',
      _manual.replaceFirst(
        '\targuments = {\n\t\t$_executable\n\t\thost\n\t\tstart\n\t\t--foreground\n\t}',
        '\targuments = $_executable',
      ),
    ),
    ('duplicate mask', _with_fields('\tumask = 7')),
    (
      'duplicate property',
      _manual.replaceFirst(
        'properties = inferred program',
        'properties = inferred program | inferred program',
      ),
    ),
    (
      'duplicate argument block',
      _with_fields('\targuments = {\n\t\t$_executable\n\t}'),
    ),
    (
      'duplicate job service name',
      _manual.replaceFirst(
        '\t\tXPC_SERVICE_NAME => $_label',
        '\t\tXPC_SERVICE_NAME => $_label\n\t\tXPC_SERVICE_NAME => $_label',
      ),
    ),
    (
      'job environment without the service name',
      _manual.replaceFirst('\t\tXPC_SERVICE_NAME => $_label\n', ''),
    ),
    (
      'malformed job environment entry',
      _manual.replaceFirst(
        '\t\tXPC_SERVICE_NAME => $_label',
        '\t\tXPC_SERVICE_NAME = $_label',
      ),
    ),
    (
      'nested configuration cannot supply missing top-level evidence',
      _with_fields('\tresource coalition = {\n\t\tumask = 7\n\t}')
          .replaceFirst('\tumask = 7\n', ''),
    ),
    (
      'unrelated unclosed block',
      _with_fields('\tnative details = {\n\t\tstate = running'),
    ),
    (
      'duplicate activation block',
      _with_fields(
        '\tendpoints = {\n\t\tendpoint = value\n\t}\n'
        '\tendpoints = {\n\t\tendpoint = value\n\t}',
      ),
    ),
    (
      'activation block rendered as a scalar',
      _with_fields('\tendpoints = value'),
    ),
    ('empty activation block', _with_fields('\tendpoints = {\n\t}')),
    (
      'duplicate interval',
      _with_fields(
        '\trun interval = 600 seconds\n\trun interval = 600 seconds',
      ),
    ),
    (
      'malformed property separator',
      _manual.replaceFirst(
        'properties = inferred program',
        'properties = inferred program|runatload',
      ),
    ),
    (
      'contradictory session fields',
      _manual.replaceFirst('asid = 100021', 'asid = 100022'),
    ),
    ('stopped with contradictory PID', _with_fields('\tpid = 42')),
    ('stopped with duplicate zero PID', _with_fields('\tpid = 0\n\tpid = 0')),
    ('stopped with PID block', _with_fields('\tpid = {\n\t}')),
    (
      'unrecognized service state',
      _manual.replaceFirst('state = not running', 'state = invented'),
    ),
    (
      'arguments cut by unexpected newline',
      _manual.replaceFirst('host\n', 'host\nnonindented\n'),
    ),
  ]) {
    test('$name leaves compatibility unknown', () {
      expect(_interpret(output).matches_configuration, isNull);
    });
  }

  for (final (name, output) in [
    (
      'different creation mask',
      _manual.replaceFirst('umask = 7', 'umask = 77'),
    ),
    (
      'extra argument',
      _manual.replaceFirst(
        '\t\t--foreground\n',
        '\t\t--foreground\n\t\t--extra\n',
      ),
    ),
    (
      'argument with trailing space',
      _manual.replaceFirst('start\n', 'start \n'),
    ),
    (
      'explicit Program',
      _manual.replaceFirst('properties = inferred program', 'properties = '),
    ),
    (
      'on-mount activation',
      _manual.replaceFirst(
        'properties = inferred program',
        'properties = inferred program | start on fs mount',
      ),
    ),
    (
      'unexpected job environment',
      _manual.replaceFirst(
        '\t\tOSLogRateLimit',
        '\t\tRUDRA_FIXTURE => isolated\n\t\tOSLogRateLimit',
      ),
    ),
    (
      'explicit job PATH matching the default',
      _manual.replaceFirst(
        '\t\tOSLogRateLimit',
        '\t\tPATH => /usr/bin:/bin:/usr/sbin:/sbin\n\t\tOSLogRateLimit',
      ),
    ),
    (
      'explicit job SSH agent matching the inherited value',
      _manual.replaceFirst(
        '\t\tOSLogRateLimit',
        '\t\tSSH_AUTH_SOCK => /var/run/com.apple.launchd.ABC123/Listeners\n'
            '\t\tOSLogRateLimit',
      ),
    ),
    (
      'different job service name',
      _manual.replaceFirst(
        'XPC_SERVICE_NAME => $_label',
        'XPC_SERVICE_NAME => other',
      ),
    ),
    (
      'explicit wait for debugger',
      _with_fields('\tstarted suspended = 1').replaceFirst(
        'properties = inferred program',
        'properties = wait for debugger | inferred program | unrelated flag',
      ),
    ),
    (
      'explicit pressured exit and transactions',
      _manual.replaceFirst(
        'properties = inferred program',
        'properties = supports transactions | supports pressured exit | inferred program',
      ),
    ),
    (
      'single-launch policy',
      _manual.replaceFirst(
        'properties = inferred program',
        'properties = launch only once | inferred program',
      ),
    ),
    (
      'redirected standard output',
      _with_fields('\tstdout path = /private/tmp/fixture.log'),
    ),
    (
      'configured working directory',
      _with_fields('\tworking directory = /private/tmp'),
    ),
    ('interval activation', _with_fields('\trun interval = 7200 seconds')),
    (
      'calendar or conditional activation',
      _with_fields('''
\tevent triggers = {
\t\tcom.apple.launchd.PathState => {
\t\t\tdescriptor = {
\t\t\t\t"PathState" => {
\t\t\t\t\t"/private/tmp/missing" => true
\t\t\t\t}
\t\t\t}
\t\t}
\t}'''),
    ),
    (
      'Mach service activation',
      _with_fields('''
\tendpoints = {
\t\t"fixture.endpoint" = {
\t\t\tactive = 0
\t\t}
\t}'''),
    ),
    (
      'socket activation',
      _with_fields('''
\tsockets = {
\t\t"fixture" = {
\t\t\tsockets = {
\t\t\t\t44 (no bytes to read)
\t\t\t}
\t\t}
\t}'''),
    ),
  ]) {
    test('$name is visibly incompatible', () {
      expect(_interpret(output).matches_configuration, isFalse);
    });
  }

  test('visible compatibility and execution remain separate', () {
    final output = _manual.replaceFirst(
      'state = not running',
      'state = spawn scheduled',
    );
    final observed = _interpret(output);
    expect(observed.registered, isTrue);
    expect(observed.running, isNull);
    expect(observed.matches_configuration, isTrue);
  });
}
