import 'dart:async';

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:rudra_cli/rudra_cli.dart';
import 'package:rudra_cli/src/features/acceptance/application/flow_processes.dart';
import 'package:rudra_cli/src/features/acceptance/application/flow_report.dart';
import 'package:rudra_cli/src/features/acceptance/application/macos_acceptance_machine.dart';
import 'package:rudra_cli/src/features/acceptance/application/macos_host_installation_flow.dart';
import 'package:rudra_cli/src/features/acceptance/cli/acceptance_cli_module.dart';
import 'package:rudra_cli/src/features/dev_tools/application/dev_tasks.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:test/test.dart';

/// Exercises both scenarios with isolated artifacts and simulated hosts.
/// Only the timeout test starts a real process, using an unprivileged sleep.
void main() {
  test('only the development module registers the flow commands', () async {
    final output = StringBuffer();
    final errors = StringBuffer();
    RudraCli development() =>
        RudraCli(
          profile: CliBuildProfile.development,
          output: output,
          error_output: errors,
        )..register_module(
          AcceptanceCliModule(
            DevTasks(
              Directory.current,
              command_contributions: () => [],
              output: output,
              error_output: errors,
            ),
            output,
          ),
        );

    expect(await RudraCli(error_output: errors).run(['flow', 'list']), 64);
    expect(await development().run(['flow', 'list']), 0);
    expect(output.toString(), contains('macos-host-installation'));
    expect(await development().run(['flow', 'run', 'unknown']), 64);
    expect(errors.toString(), contains('Unknown acceptance flow unknown.'));
    expect(
      await development().run([
        'flow',
        'run',
        '--no-allow-system-changes',
        'unknown',
      ]),
      64,
    );
    const flow = ['flow', 'run', 'macos-host-installation'];
    expect(await development().run(flow), 64);
    expect(errors.toString(), contains('Select an acceptance scenario'));
    expect(await development().run([...flow, '--scenario', 'unsupported']), 64);
    expect(
      await development().run([...flow, '--scenario', 'existing-installation']),
      64,
    );
    expect(errors.toString(), contains('regression requires --bundle'));
  });

  late _Fixture fixture;

  setUp(() async {
    fixture = _Fixture(await Directory.systemTemp.createTemp('ruk-flow-test-'));
  });

  tearDown(() async {
    if (fixture.diagnostics.isNotEmpty)
      printOnFailure('${fixture.diagnostics}');
    await fixture.root.delete(recursive: true);
  });

  test(
    'default run only previews the existing build and writes a report',
    () async {
      final result = await fixture.run();
      expect(result, 78);
      expect(fixture.commands, ['plan']);
      final report = await fixture.read_report();
      expect(report['flow'], 'macos-host-installation');
      expect(report['scenario'], 'fresh-installation');
      expect(report['artifact'], endsWith('/build/rudra-cli/bundle/Rudra.app'));
      expect(report['started_at'], isNotNull);
      expect(report['completed_at'], isNotNull);
      expect(report['status'], 'incomplete');
      expect(_statuses(report), [
        'passed',
        'skipped',
        'passed',
        ...List.filled(8, 'skipped'),
      ]);
      expect(fixture.output.toString(), contains('Read-only preview'));
    },
  );

  test(
    'authorized fresh case runs all stages and records contention',
    () async {
      expect(await fixture.run(authorized: true), 0);
      expect(
        fixture.output.toString(),
        contains('Production build verified: '),
      );
      expect(fixture.diagnostics.toString(), isEmpty);
      expect(fixture.commands, [
        'authorize',
        'build',
        'sign',
        'help',
        'flow',
        'plan',
        'install',
        'login-status',
        'verify',
        'install',
        'verify',
        'start',
        'ls',
        'images',
        'install',
        'uninstall',
        'start',
        'managed-stop',
        'ls',
        'stop',
        'ls',
        'login-status',
        'uninstall',
        'install',
        'verify',
        'verify',
        'login-status',
        'managed-start',
        'login-status',
        'managed-start',
        'ls',
        'login-enable',
        'login-status',
        'login-enable',
        'login-disable',
        'ls',
        'managed-stop',
        'managed-stop',
        'login-status',
        'ls',
        'login-disable',
        'login-disable',
        'login-status',
      ]);
      final report = await fixture.read_report();
      expect(report['status'], 'passed');
      expect(report['scenario'], 'fresh-installation');
      expect(report['details']['artifact_origin'], 'retained_build');
      await fixture.expect_artifact(report);
      expect(_statuses(report), everyElement('passed'));
      expect(report['cleanup'], [
        {
          'pid': 12,
          'status': 'passed',
          'forced': false,
          'observed_exit_status': 0,
        },
      ]);
      final stages = report['stages'] as List;
      final contention = stages.singleWhere(
        (stage) => stage['name'] == 'contention',
      );
      final processes = contention['processes'] as List;
      expect(
        processes.take(3).map((process) => process['expected_exit_status']),
        [75, 75, 75],
      );
      expect(
        processes.take(3).map((process) => process['observed_exit_status']),
        [75, 75, 75],
      );
    },
  );

  test('a fresh run blocks on an existing private runtime', () async {
    fixture.machine.provisioned = true;
    fixture.machine.lock_created = true;

    expect(await fixture.run(authorized: true), 78);
    expect(fixture.commands.last, 'plan');
    expect(fixture.commands, isNot(contains('install')));
    expect(fixture.commands, isNot(contains('uninstall')));
    expect(fixture.machine.resource(fixture.machine.runtime), isNotNull);
    expect(fixture.machine.resource(fixture.machine.lock), isNotNull);
    final report = await fixture.read_report();
    expect(report['status'], 'blocked');
    expect(report['details']['installation_state'], 'already_satisfied');
    expect(_statuses(report)[2], 'blocked');
  });

  test(
    'machine removal runs both scopes and verifies a final empty inventory',
    () async {
      expect(
        await fixture.run(
          authorized: true,
          scenario: MacOsAcceptanceScenario.machineRemoval,
        ),
        0,
      );
      final report = await fixture.read_report();
      expect(report['status'], 'passed');
      expect(
        fixture.commands.where((command) => command == 'uninstall-all'),
        hasLength(2),
      );
      expect(
        fixture.commands.where((command) => command == 'purge'),
        hasLength(4),
      );
      expect(fixture.commands.last, 'plan-purge');
      expect(fixture.machine.shared, isFalse);
      expect(fixture.machine.coordinated, isFalse);
    },
  );

  test(
    'machine acceptance blocks a pre-existing installation before mutation',
    () async {
      fixture.machine.provisioned = true;
      expect(
        await fixture.run(
          authorized: true,
          scenario: MacOsAcceptanceScenario.machineRemoval,
        ),
        78,
      );
      expect(fixture.commands, isNot(contains('install')));
      expect(fixture.commands, isNot(contains('purge')));
    },
  );

  test(
    'regression preserves the existing runtime and passes without uninstall',
    () async {
      fixture.machine.provisioned = true;
      fixture.machine.lock_created = true;
      fixture.machine.recovery = true;
      final bundle = '${fixture.root.path}/retained/bundle';
      await fixture.write_bundle(bundle);
      expect(
        await fixture.run(
          authorized: true,
          bundle: bundle,
          scenario: MacOsAcceptanceScenario.existingInstallation,
        ),
        0,
      );
      expect(fixture.commands, isNot(contains('build')));
      expect(fixture.commands, isNot(contains('uninstall')));
      expect(fixture.machine.resource(fixture.machine.runtime), _runtime);
      expect(fixture.machine.resource(fixture.machine.lock), _lock);
      final report = await fixture.read_report();
      expect(report['artifact'], bundle);
      expect(report['status'], 'passed');
      expect(report['scenario'], 'existing-installation');
      expect(report['details']['artifact_origin'], 'explicit_bundle');
      expect(report['details']['installation_state'], 'already_satisfied');
      expect(_statuses(report), [
        ...List.filled(8, 'passed'),
        'notApplicable',
        'passed',
        'notApplicable',
      ]);
    },
  );

  test('regression blocks on an incomplete installation', () async {
    final bundle = '${fixture.root.path}/retained/bundle';
    await fixture.write_bundle(bundle);
    expect(
      await fixture.run(
        authorized: true,
        bundle: bundle,
        scenario: MacOsAcceptanceScenario.existingInstallation,
      ),
      78,
    );
    expect(fixture.commands.last, 'plan');
    expect(fixture.commands, isNot(contains('install')));
    final report = await fixture.read_report();
    expect(report['status'], 'blocked');
    expect(_statuses(report)[8], 'notApplicable');
  });

  test(
    'fresh acceptance stays incomplete when removal loses provenance',
    () async {
      fixture.replace_lock_on_stop = true;
      expect(await fixture.run(authorized: true), 78);
      expect(
        fixture.commands.where((command) => command == 'uninstall'),
        hasLength(1),
      );
      final report = await fixture.read_report();
      expect(report['status'], 'incomplete');
      expect(_statuses(report)[8], 'skipped');
      expect(report['stages'][8]['required'], true);
    },
  );

  test(
    'regression fails if an existing private resource was replaced',
    () async {
      fixture.machine.provisioned = true;
      fixture.machine.lock_created = true;
      fixture.machine.recovery = true;
      fixture.replace_lock_on_stop = true;
      final bundle = '${fixture.root.path}/prior/bundle';
      await fixture.write_bundle(bundle);
      expect(
        await fixture.run(
          authorized: true,
          bundle: bundle,
          scenario: MacOsAcceptanceScenario.existingInstallation,
        ),
        70,
      );
      expect(fixture.commands, isNot(contains('uninstall')));
      final report = await fixture.read_report();
      expect(_statuses(report)[9], 'failed');
    },
  );

  test(
    'preview retains a byte-for-byte copy and keeps older artifacts',
    () async {
      fixture.machine.provisioned = true;
      final bundle = '${fixture.root.path}/legacy/bundle';
      final retention = await Directory('${fixture.root.path}/retained')
          .create();
      final existing = await fixture.write_bundle(
        '${retention.path}/old/bundle',
      );
      await fixture.write_bundle(bundle);
      expect(
        await fixture.run(
          bundle: bundle,
          retain_in: retention.path,
          scenario: MacOsAcceptanceScenario.existingInstallation,
        ),
        78,
      );
      expect(fixture.commands, ['copy', 'help', 'flow', 'plan']);
      final report = await fixture.read_report();
      await fixture.expect_artifact(report);
      expect(
        report['artifact'],
        startsWith('${retention.path}/rudra-acceptance-'),
      );
      expect(report['details']['artifact_origin'], 'retained_copy');
      expect(report['details']['artifact_input'], bundle);
      expect(
        await File('$bundle/Contents/MacOS/rudra').readAsBytes(),
        await existing.readAsBytes(),
      );
      expect(await Directory(bundle).exists(), true);
      expect(_statuses(report)[8], 'notApplicable');
    },
  );

  test('modified retained copy stops before any product command', () async {
    fixture.corrupt_copy = true;
    final bundle = '${fixture.root.path}/legacy/bundle';
    await fixture.write_bundle(bundle);
    expect(await fixture.run(bundle: bundle, retain_in: fixture.root.path), 70);
    expect(fixture.commands, ['copy']);
    final report = await fixture.read_report();
    expect(report['status'], 'failed');
  });

  test('an incompatible plan blocks before installation', () async {
    fixture.incompatible_bundle = true;
    expect(await fixture.run(authorized: true), 78);
    expect(fixture.commands.last, 'plan');
    expect(fixture.commands, isNot(contains('install')));
    final report = await fixture.read_report();
    expect(report['status'], 'blocked');
    expect(
      report['details']['installation_state'],
      'incompatible_or_inaccessible',
    );
    expect(
      report['details']['planned_responsibilities']['executable.bundle'],
      'blocked',
    );
  });

  test(
    'a changed database during idempotency fails before host execution',
    () async {
      fixture.change_database_on_repeat = true;
      expect(await fixture.run(authorized: true), 70);
      expect(fixture.commands, isNot(contains('start')));
      final report = await fixture.read_report();
      expect(report['status'], 'failed');
      expect(_statuses(report), [
        ...List.filled(4, 'passed'),
        'failed',
        ...List.filled(6, 'notAttempted'),
      ]);
    },
  );

  test(
    'a failed client check stops the owned host and halts later stages',
    () async {
      fixture.client_exit = 70;
      expect(await fixture.run(authorized: true), 70);
      expect(fixture.commands.last, 'stop');
      expect(fixture.machine.running, false);
      expect(fixture.commands, isNot(contains('uninstall')));
      final report = await fixture.read_report();
      expect(report['status'], 'failed');
      expect(report['cleanup'], isNotEmpty);
    },
  );

  test('an environmental blocker is reported separately', () async {
    fixture.machine.blocker = 'Existing host holds ownership.';
    expect(await fixture.run(authorized: true), 78);
    final report = await fixture.read_report();
    expect(report['status'], 'blocked');
    expect(report['environmental_blockers'], [
      {'stage': 'preflight', 'reason': 'Existing host holds ownership.'},
    ]);
    expect(fixture.commands, isEmpty);
  });

  test(
    'a timed-out subprocess is terminated and its exit is recorded',
    () async {
      final processes = FlowProcesses(Directory('../..').absolute);
      final stage = FlowStage('timeout');
      await expectLater(
        run_flow_process(
          processes.start,
          const FlowInvocation(
            '/bin/sleep',
            ['60'],
            separate_group: true,
            timeout: Duration(milliseconds: 500),
          ),
          stage,
        ),
        throwsA(isA<TimeoutException>()),
      );
      expect(stage.processes.single['termination'], 'terminated');
      expect(stage.processes.single['observed_exit_status'], isNotNull);
    },
    skip: !Platform.isMacOS,
  );

  test(
    'removal refuses resources without matching creation and lock evidence',
    () {
      expect(
        may_remove_runtime(
          created: null,
          current: _runtime,
          lock_absent_at_launch: true,
          owned_lock: _lock,
          current_lock: _lock,
          endpoint_absent: true,
        ),
        false,
      );
      expect(
        may_remove_runtime(
          created: _runtime,
          current: _runtime,
          lock_absent_at_launch: true,
          owned_lock: _lock,
          current_lock: _runtime,
          endpoint_absent: true,
        ),
        false,
      );
    },
  );
}

/// Reads the ordered stage status values from a decoded [report].
List<String> _statuses(Map<String, dynamic> report) =>
    (report['stages'] as List)
        .map((stage) => stage['status'] as String)
        .toList();

/// Expected installation responsibility identifiers in fixture CLI output.
const _steps = [
  'storage.authorized_group',
  'storage.group_membership',
  'storage.shared_directory',
  'storage.shared_database',
  'storage.runtime_parent',
  'runtime.user_directory',
  'executable.bundle',
];

/// Synthetic identity of the intended user’s private runtime.
const ResourceEvidence _runtime = (
  device: 1,
  inode: 3,
  uid: 501,
  gid: 20,
  mode: 0,
  digest: null,
);

/// Synthetic identity of the expected ownership lock.
const ResourceEvidence _lock = (
  device: 1,
  inode: 4,
  uid: 501,
  gid: 20,
  mode: 0,
  digest: null,
);

/// Stable synthetic SHA-256 evidence for persisted resources.
const ResourceEvidence _file = (
  device: 1,
  inode: 5,
  uid: 0,
  gid: 0,
  mode: 0,
  digest: 'fixture',
);

/// Provides a test-owned output tree and simulates product subprocesses.
final class _Fixture {
  /// Uses [root] for reports, bundle inputs, and retained outputs.
  _Fixture(this.root);

  /// Temporary directory cleaned up by the test.
  final Directory root;

  /// Terminal summary captured for assertions.
  final output = StringBuffer();

  /// Captured verification diagnostics available on test failure.
  final diagnostics = StringBuffer();

  /// Executed fixture operations in chronological order.
  final commands = <String>[];

  /// Native observations backed by simulated resource identities.
  late final machine = _Machine(_start);

  /// Makes the repeated install change database evidence.
  bool change_database_on_repeat = false;

  /// Makes production planning reject executable equivalence.
  bool incompatible_bundle = false;

  /// Changes the retained executable before fingerprint comparison.
  bool corrupt_copy = false;

  /// Simulates unrelated replacement of the existing lock at shutdown.
  bool replace_lock_on_stop = false;

  /// Optional failure status for a request to the running host.
  int? client_exit;

  /// Service Management status, independent of the simulated running host.
  String login_status = 'not_found';

  /// Whether this test's running host responds to managed shutdown.
  bool managed = false;

  /// Runs [scenario] in the isolated tree with simulated native operations.
  ///
  /// [authorized] enables the acceptance stages. [bundle] and [retain_in]
  /// supply fixture paths for the source and retention location.
  Future<int> run({
    bool authorized = false,
    String? bundle,
    String? retain_in,
    MacOsAcceptanceScenario scenario =
        MacOsAcceptanceScenario.freshInstallation,
  }) async {
    if (!authorized && bundle == null) {
      await write_bundle('${root.path}/build/rudra-cli/bundle/Rudra.app');
    }
    return MacOsHostInstallationFlow(
      DevTasks(
        root,
        command_contributions: () => [],
        output: output,
        error_output: diagnostics,
      ),
      start: _start,
      machine: machine,
    ).run(
      scenario: scenario,
      allow_system_changes: authorized,
      bundle: bundle,
      retain_in: retain_in ?? (authorized && bundle == null ? root.path : null),
      output: output,
    );
  }

  /// Creates a small source tree at [path] and returns its executable file.
  Future<File> write_bundle(String path) async {
    final binary = await File('$path/Contents/MacOS/rudra')
        .create(recursive: true);
    await binary.writeAsBytes([1, 2, 3]);
    final library = await File('$path/Contents/lib/libsqlite3.dylib')
        .create(recursive: true);
    await library.writeAsBytes([4, 5, 6]);
    await File('$path/Contents/Info.plist')
        .writeAsString(MacOsResourceLayout.info_plist);
    final agent = await File('$path/${MacOsResourceLayout.login_agent_path}')
        .create(recursive: true);
    await agent.writeAsString(MacOsResourceLayout.login_agent_plist);
    return binary;
  }

  /// Checks layout, bytes and SHA-256 evidence in [report].
  Future<void> expect_artifact(Map<String, dynamic> report) async {
    final artifact = report['artifact'] as String;
    expect(await File('$artifact/Contents/MacOS/rudra').readAsBytes(), [
      1,
      2,
      3,
    ]);
    expect(
      await File('$artifact/Contents/lib/libsqlite3.dylib').readAsBytes(),
      [4, 5, 6],
    );
    expect(report['artifact_fingerprints'], {
      'algorithm': 'sha256',
      'entries': await machine.fingerprint_bundle(artifact),
    });
  }

  /// Returns the sole run report as decoded JSON.
  Future<Map<String, dynamic>> read_report() async {
    final entries = await Directory('${root.path}/build/flows').list().toList();
    return jsonDecode(
      await File('${entries.single.path}/report.json').readAsString(),
    ) as Map<String, dynamic>;
  }

  /// Simulates [invocation] and records [expected] alongside observed status
  /// in [stage]. The owned host stays active until its child handle is stopped.
  Future<FlowChild> _start(
    FlowInvocation invocation,
    FlowStage stage,
    int? expected,
  ) async {
    var arguments = invocation.arguments;
    final elevated = invocation.executable == '/usr/bin/sudo';
    if (elevated && arguments.last != '-v') arguments = arguments.sublist(3);
    final command = switch (arguments) {
      ['host', 'plan', '--uninstall', '--all', '--purge'] => 'plan-purge',
      ['host', 'uninstall', '--all'] => 'uninstall-all',
      ['host', 'uninstall', '--all', '--purge'] => 'purge',
      ['-n', '-v'] => 'authorize',
      ['build', ...] => 'build',
      ['-pR', _, _] => 'copy',
      ['--help'] => 'help',
      ['--force', '--deep', '--sign', '-', _] => 'sign',
      ['flow', 'list'] => 'flow',
      ['_host-login', 'status'] => 'login-status',
      ['host', 'start'] => 'managed-start',
      ['host', 'stop'] => 'managed-stop',
      ['host', 'login', final operation] => 'login-$operation',
      ['host', final operation, ...] => operation,
      ['ls', ...] => 'ls',
      ['-a', '-p', ...] => 'images',
      _ => throw StateError('Unexpected arguments ${invocation.arguments}.'),
    };
    commands.add(command);
    stage.processes.add({
      'executable': invocation.executable,
      'arguments': invocation.arguments,
      'expected_exit_status': expected,
      'observed_exit_status': null,
    });
    final evidence = stage.processes.last;

    FlowChild result(int code, [String stdout = '', String stderr = '']) {
      evidence['observed_exit_status'] = code;
      evidence['stdout'] = stdout;
      return _Child(ProcessResult(12, code, stdout, stderr));
    }

    String lines(String status) =>
        _steps.map((step) => '$step: $status').join('\n');
    switch (command) {
      case 'build':
        final output = arguments.singleWhere(
          (arg) => arg.startsWith('--output='),
        );
        final raw = '${output.substring('--output='.length)}/bundle';
        final binary = await File('$raw/bin/rudra').create(recursive: true);
        await binary.writeAsBytes([1, 2, 3]);
        final library = await File('$raw/lib/libsqlite3.dylib')
            .create(recursive: true);
        await library.writeAsBytes([4, 5, 6]);
        return result(0);
      case 'copy':
        final source = arguments[1];
        final destination = arguments.last;
        for (final path in [
          'Contents/MacOS/rudra',
          'Contents/lib/libsqlite3.dylib',
          'Contents/Info.plist',
          MacOsResourceLayout.login_agent_path,
        ]) {
          final target = File('$destination/$path');
          await target.parent.create(recursive: true);
          await File('$source/$path').copy(target.path);
        }
        if (corrupt_copy) {
          await File('$destination/Contents/MacOS/rudra').writeAsBytes([8, 9]);
        }
        return result(0);
      case 'sign':
        return result(0);
      case 'help':
        return result(0, '  about     About\n');
      case 'flow':
        return result(64);
      case 'plan-purge':
        if (machine.shared) return result(0, 'Resources satisfied: false');
        return result(
          0,
          [
            'Host uninstall inspection',
            for (final step in [
              'login.registration',
              'service.user_coordination',
              'runtime.user_directory',
              'executable.bundle',
              'storage.runtime_parent',
              'storage.shared_database',
              'storage.shared_directory',
              'storage.authorized_group',
              'login.confirmation',
              'installation.coordination',
            ]) ...['$step: satisfied', '  Observed absence.'],
            'Plan executable: true',
            'Resources satisfied: true',
          ].join('\n'),
        );
      case 'uninstall-all':
      case 'purge':
        if (command == 'purge' && invocation.standard_input != 'yes\n') {
          return result(0, 'Rudra purge declined.');
        }
        expect(machine.running, isFalse);
        machine.provisioned = false;
        machine.lock_created = false;
        machine.service_lock_created = false;
        machine.coordinated = false;
        login_status = 'not_registered';
        if (command == 'purge') {
          machine.shared = false;
          machine.recovery = false;
        }
        return result(0);
      case 'plan':
        if (incompatible_bundle) {
          return result(
            78,
            lines('satisfied').replaceFirst(
              'executable.bundle: satisfied',
              'executable.bundle: blocked',
            ),
          );
        }
        return result(
          0,
          lines(machine.provisioned ? 'satisfied' : 'change_required'),
        );
      case 'install':
        if (machine.running) return result(75);
        final already = machine.provisioned;
        if (already && change_database_on_repeat) machine.database = _lock;
        machine.shared = true;
        machine.coordinated = true;
        machine.provisioned = true;
        return result(0, lines(already ? 'unchanged' : 'applied'));
      case 'uninstall':
        if (machine.running) return result(75);
        machine.provisioned = false;
        machine.lock_created = false;
        machine.service_lock_created = false;
        return result(0);
      case 'start':
        if (machine.running) return result(75);
        machine.running = true;
        machine.lock_created = true;
        machine.recovery = true;
        return _Child(
          null,
          on_stop: () {
            commands.add('stop');
            machine.running = false;
            if (replace_lock_on_stop) machine.lock_identity = _file;
            evidence['observed_exit_status'] = 0;
          },
        );
      case 'managed-start':
        machine.running = true;
        managed = true;
        return result(0, 'Start Rudra automatically when you log in?');
      case 'managed-stop':
        machine.service_lock_created = true;
        if (machine.running && !managed) {
          return result(70, '', 'Rudra is running in the foreground.');
        }
        machine.running = false;
        managed = false;
        return result(0);
      case 'login-status':
        return result(0, login_status);
      case 'login-enable':
        login_status = 'enabled';
        return result(0);
      case 'login-disable':
        if (machine.running) {
          return result(70, '', 'Stop it before disabling automatic login.');
        }
        login_status = 'not_registered';
        return result(0);
      case 'ls':
        return result(machine.running ? client_exit ?? 0 : 69);
      case 'images':
        return result(
          0,
          'ftxt\nn${MacOsAcceptanceMachine.installed_library}\nf15\nn${machine.lock}\n',
        );
      default:
        return result(0);
    }
  }
}

/// Tracks production-like resource observations without reading system paths.
final class _Machine extends MacOsAcceptanceMachine {
  /// Receives the fixture [start] callback through the base constructor.
  _Machine(super.start);

  /// Whether a private runtime has been provisioned.
  bool provisioned = false;

  /// Whether simulated machine-wide resources have been provisioned.
  bool shared = false;
  bool coordinated = false;
  bool service_lock_created = false;

  /// Whether the per-user lock exists.
  bool lock_created = false;

  /// Whether the fake foreground process owns the native endpoint.
  bool running = false;

  /// Whether simulated WAL and SHM sidecars are present.
  bool recovery = false;

  /// Preflight failure used to exercise blocked classification.
  String? blocker;

  /// Current database identity and contents evidence.
  ResourceEvidence database = _file;

  /// Observed identity of the current per-user lock.
  ResourceEvidence lock_identity = _lock;

  /// Synthetic effective UID used to derive runtime paths.
  @override
  int get uid => 501;

  /// Synthetic explicit username for installer calls.
  @override
  String get username => 'fixture';

  /// Establishes the fixture’s initial layout or throws its configured blocker.
  @override
  Future<void> preflight(FlowStage stage, {required bool authorized}) async {
    if (blocker != null) throw FlowBlocked(blocker!);
    shared = provisioned;
    coordinated = provisioned;
  }

  @override
  String get service_lock =>
      '/fixture/Library/${MacOsResourceLayout.service_lock_name}';

  /// Leaves executable structure checks to the isolated build fixtures.
  @override
  void check_bundle(FlowStage stage, String bundle) {}

  /// Allows a test-owned temporary directory to stand in for durable storage.
  @override
  void validate_artifact_parent(String path) {}

  /// Hashes the actual fixture files so copying and corruption are observable.
  @override
  Future<Map<String, String?>> fingerprint_bundle(String bundle) async => {
    await for (final entry in Directory(bundle).list(recursive: true))
      entry.path.substring(bundle.length + 1): entry is File
          ? sha256.convert(await entry.readAsBytes()).toString()
          : null,
  };

  /// Uses fake planned resource evidence in place of native validators.
  @override
  Future<void> verify_provisioned(
    FlowStage stage,
    InstallationEvidence evidence,
  ) async {}

  /// Leaves endpoint ownership to the simulated child state.
  @override
  Future<void> verify_endpoint(FlowStage stage) async {}

  /// Reports contention while the fake foreground child owns the locks.
  @override
  bool lock_available(String path) => !running;

  /// Returns synthetic metadata for [path] without checking the real filesystem.
  @override
  ResourceEvidence? resource(String path) => switch (path) {
    final path when path == runtime => provisioned ? _runtime : null,
    final path when path == service_lock => service_lock_created ? _lock : null,
    final path when path == lock => lock_created ? lock_identity : null,
    final path when path == endpoint => running ? _file : null,
    _ => _file,
  };

  /// Returns a snapshot of the simulated layout and persistence.
  @override
  Future<InstallationEvidence> observe(
    FlowStage stage, {
    bool hash_files = true,
  }) async {
    const path = MacOsResourceLayout.database_path;
    return InstallationEvidence(
      shared
          ? (name: 'rudra', gid: 901, real_name: 'Rudra Authorized Users')
          : null,
      shared,
      {
        for (final path in private_paths) path: resource(path),
        MacOsResourceLayout.installation_lock: coordinated ? _lock : null,
        MacOsResourceLayout.bundle_directory: coordinated ? _runtime : null,
        MacOsResourceLayout.runtime_directory: coordinated ? _runtime : null,
        path: shared ? database : null,
        '$path-wal': recovery ? _file : null,
        '$path-shm': recovery ? _file : null,
      },
    );
  }
}

/// Supplies a completed command or an owned simulated running host.
final class _Child implements FlowChild {
  /// Uses [_result] for a completed child, or [on_stop] for its live lifecycle.
  _Child(this._result, {this.on_stop});

  /// Null until the simulated child has exited.
  ProcessResult? _result;

  /// Updates fixture ownership when the live child stops.
  final void Function()? on_stop;

  /// Stable simulated process identifier.
  @override
  int get pid => 12;

  /// Whether the simulated process has recorded its exit.
  @override
  bool get exited => _result != null;

  /// Returns the recorded result for a completed short command.
  @override
  Future<ProcessResult> wait(Duration timeout) async => _result!;

  /// Records a graceful child exit and calls the fixture shutdown hook.
  @override
  Future<({bool forced, ProcessResult result})> stop() async {
    on_stop?.call();
    return (forced: false, result: _result ??= ProcessResult(pid, 0, '', ''));
  }
}
