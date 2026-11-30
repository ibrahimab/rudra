import 'dart:async';

import 'dart:convert';
import 'dart:io';

import 'package:rudra_cli/rudra_cli.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:test/test.dart';

import '../../../tool/src/dev_tasks.dart';
import '../../../tool/src/dev_tools_cli_module.dart';
import '../../../tool/src/flows/flow_processes.dart';
import '../../../tool/src/flows/flow_report.dart';
import '../../../tool/src/flows/macos_acceptance_machine.dart';
import '../../../tool/src/flows/macos_host_installation_flow.dart';

void main() {
  test('only the development module registers the flow commands', () async {
    final errors = StringBuffer();
    RudraCli development() =>
        RudraCli(error_output: errors)
          ..register_module(DevToolsCliModule(DevTasks(Directory.current)));

    expect(await RudraCli(error_output: errors).run(['flow', 'list']), 64);
    expect(await development().run(['flow', 'list']), 0);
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
  });

  late _Fixture fixture;

  setUp(() async {
    fixture = _Fixture(await Directory.systemTemp.createTemp('ruk-flow-test-'));
  });

  tearDown(() => fixture.root.delete(recursive: true));

  test(
    'default run only previews the existing build and writes a report',
    () async {
      final result = await fixture.run();
      expect(result, 78);
      expect(fixture.commands, ['plan']);
      final report = await fixture.read_report();
      expect(report['flow'], 'macos-host-installation');
      expect(report['artifact'], endsWith('/build/rudra-cli/bundle'));
      expect(report['started_at'], isNotNull);
      expect(report['completed_at'], isNotNull);
      expect(report['status'], 'incomplete');
      expect(_statuses(report), [
        'passed',
        'skipped',
        'passed',
        ...List.filled(7, 'skipped'),
      ]);
      expect(fixture.output.toString(), contains('Read-only preview'));
    },
  );

  test(
    'authorized fresh case runs all stages and records contention',
    () async {
      expect(await fixture.run(authorized: true), 0);
      expect(fixture.commands, [
        'authorize',
        'build',
        'help',
        'flow',
        'plan',
        'install',
        'verify',
        'install',
        'verify',
        'start',
        'ls',
        'images',
        'install',
        'uninstall',
        'start',
        'ls',
        'stop',
        'ls',
        'uninstall',
        'install',
        'verify',
        'verify',
      ]);
      final report = await fixture.read_report();
      expect(report['status'], 'passed');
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

  test('an existing runtime survives and removal remains incomplete', () async {
    fixture.machine.provisioned = true;
    fixture.machine.lock_created = true;

    expect(await fixture.run(authorized: true), 78);
    expect(
      fixture.commands.where((command) => command == 'uninstall'),
      hasLength(1),
    );
    expect(fixture.machine.resource(fixture.machine.runtime), isNotNull);
    expect(fixture.machine.resource(fixture.machine.lock), isNotNull);
    final report = await fixture.read_report();
    expect(report['status'], 'incomplete');
    expect(report['details']['installation_state'], 'already_satisfied');
    expect(report['details']['runtime_creation_confirmed'], false);
    expect(_statuses(report), [
      ...List.filled(8, 'passed'),
      'skipped',
      'passed',
    ]);
  });

  test(
    'a repeat can select the exact retained artifact without building',
    () async {
      fixture.machine.provisioned = true;
      final bundle = '${fixture.root.path}/retained/bundle';
      expect(await fixture.run(authorized: true, bundle: bundle), 78);
      expect(fixture.commands, isNot(contains('build')));
      final report = await fixture.read_report();
      expect(report['artifact'], bundle);
      expect(report['details']['artifact_origin'], 'explicit_retained_build');
      expect(report['details']['installation_state'], 'already_satisfied');
    },
  );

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
        ...List.filled(5, 'notAttempted'),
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

List<String> _statuses(Map<String, dynamic> report) =>
    (report['stages'] as List)
        .map((stage) => stage['status'] as String)
        .toList();

const _steps = [
  'storage.authorized_group',
  'storage.group_membership',
  'storage.shared_directory',
  'storage.shared_database',
  'storage.runtime_parent',
  'runtime.user_directory',
  'executable.bundle',
];

const ResourceEvidence _runtime = (
  device: 1,
  inode: 3,
  uid: 501,
  gid: 20,
  mode: 0,
  digest: null,
);
const ResourceEvidence _lock = (
  device: 1,
  inode: 4,
  uid: 501,
  gid: 20,
  mode: 0,
  digest: null,
);
const ResourceEvidence _file = (
  device: 1,
  inode: 5,
  uid: 0,
  gid: 0,
  mode: 0,
  digest: 'fixture',
);

final class _Fixture {
  _Fixture(this.root);
  final Directory root;
  final output = StringBuffer();
  final commands = <String>[];
  late final machine = _Machine(_start);
  bool change_database_on_repeat = false;
  bool incompatible_bundle = false;
  int? client_exit;

  Future<int> run({bool authorized = false, String? bundle}) =>
      MacOsHostInstallationFlow(
        DevTasks(root),
        start: _start,
        machine: machine,
        artifact_parent: root,
      ).run(allow_system_changes: authorized, bundle: bundle, output: output);

  Future<Map<String, dynamic>> read_report() async {
    final entries = await Directory('${root.path}/build/flows').list().toList();
    return jsonDecode(
      await File('${entries.single.path}/report.json').readAsString(),
    ) as Map<String, dynamic>;
  }

  Future<FlowChild> _start(
    FlowInvocation invocation,
    FlowStage stage,
    int? expected,
  ) async {
    var arguments = invocation.arguments;
    final elevated = invocation.executable == '/usr/bin/sudo';
    if (elevated && arguments.last != '-v') arguments = arguments.sublist(3);
    final command = switch (arguments) {
      ['-n', '-v'] => 'authorize',
      ['build', ...] => 'build',
      ['--help'] => 'help',
      ['flow', 'list'] => 'flow',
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

    FlowChild result(int code, [String stdout = '']) {
      evidence['observed_exit_status'] = code;
      evidence['stdout'] = stdout;
      return _Child(ProcessResult(12, code, stdout, ''));
    }

    String lines(String status) =>
        _steps.map((step) => '$step: $status').join('\n');
    switch (command) {
      case 'help':
        return result(0, '  about     About\n');
      case 'flow':
        return result(64);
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
        machine.provisioned = true;
        return result(0, lines(already ? 'unchanged' : 'applied'));
      case 'uninstall':
        if (machine.running) return result(75);
        machine.provisioned = false;
        machine.lock_created = false;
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
            evidence['observed_exit_status'] = 0;
          },
        );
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

final class _Machine extends MacOsAcceptanceMachine {
  _Machine(super.start);
  bool provisioned = false;
  bool shared = false;
  bool lock_created = false;
  bool running = false;
  bool recovery = false;
  String? blocker;
  ResourceEvidence database = _file;

  @override
  int get uid => 501;

  @override
  String get username => 'fixture';

  @override
  Future<void> preflight(FlowStage stage, {required bool authorized}) async {
    if (blocker != null) throw FlowBlocked(blocker!);
    shared = provisioned;
  }

  @override
  void check_bundle(FlowStage stage, String bundle) {}

  @override
  Future<void> verify_provisioned(
    FlowStage stage,
    InstallationEvidence evidence,
  ) async {}

  @override
  Future<void> verify_endpoint(FlowStage stage) async {}

  @override
  bool lock_available(String path) => !running;

  @override
  ResourceEvidence? resource(String path) => switch (path) {
    final path when path == runtime => provisioned ? _runtime : null,
    final path when path == lock => lock_created ? _lock : null,
    final path when path == endpoint => running ? _file : null,
    _ => _file,
  };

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
        MacOsResourceLayout.installation_lock: shared ? _lock : null,
        path: shared ? database : null,
        '$path-wal': recovery ? _file : null,
        '$path-shm': recovery ? _file : null,
      },
    );
  }
}

final class _Child implements FlowChild {
  _Child(this._result, {this.on_stop});
  ProcessResult? _result;
  final void Function()? on_stop;

  @override
  int get pid => 12;

  @override
  bool get exited => _result != null;

  @override
  Future<ProcessResult> wait(Duration timeout) async => _result!;

  @override
  Future<({bool forced, ProcessResult result})> stop() async {
    on_stop?.call();
    return (forced: false, result: _result ??= ProcessResult(pid, 0, '', ''));
  }
}
