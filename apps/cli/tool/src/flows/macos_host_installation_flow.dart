import 'dart:async';
import 'dart:io';

import 'package:rudra_cli/rudra_cli.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';

import '../dev_tasks.dart';
import 'flow_processes.dart';
import 'flow_report.dart';
import 'macos_acceptance_machine.dart';

/// Runs the installed production CLI on the intended macOS account.
final class MacOsHostInstallationFlow {
  MacOsHostInstallationFlow(
    this._tasks, {
    StartFlowChild? start,
    MacOsAcceptanceMachine? machine,
    Directory? artifact_parent,
  }) : _start = start,
       _machine = machine,
       _artifact_parent = artifact_parent ?? Directory.systemTemp;

  static const id = 'macos-host-installation';

  final DevTasks _tasks;
  final StartFlowChild? _start;
  final MacOsAcceptanceMachine? _machine;
  final Directory _artifact_parent;

  Future<int> run({
    required bool allow_system_changes,
    String? bundle,
    required StringSink output,
  }) async {
    final repo = Directory(await _tasks.repo_root.resolveSymbolicLinks());
    final reports = await Directory('${repo.path}/build/flows')
        .create(recursive: true);
    final directory = await reports.createTemp('$id-');
    final processes = FlowProcesses(repo);
    final start = _start ?? processes.start;
    final report = FlowReport(
      id: id,
      directory: directory,
      allow_system_changes: allow_system_changes,
      stages: _Stage.values.map((stage) => stage.name).toList(),
      output: output,
    );
    final session = _InstallationRun(
      _tasks,
      start,
      _machine ?? MacOsAcceptanceMachine(start),
      report,
      bundle,
      _artifact_parent,
    );

    output.writeln('Run $id as the intended non-root macOS user.');
    if (!allow_system_changes) {
      output.writeln(
        'Read-only preview: inspect the current bundle and machine, '
        'and run host plan when preflight passes.',
      );
      output.writeln(
        'An authorized run builds a production bundle, provisions '
        'it with sudo, starts and stops an owned foreground host, checks '
        'contention, and uninstalls and reinstalls only a run-created runtime.',
      );
    }
    await report.save();

    // Handle a terminal interrupt through the same process cleanup path.
    final signals = <StreamSubscription<ProcessSignal>>[];
    if (Platform.isMacOS && _start == null) {
      for (final signal in [ProcessSignal.sigint, ProcessSignal.sigterm]) {
        signals.add(
          signal.watch().listen((signal) {
            report.details['interrupted_by'] = signal.name;
            processes.interrupt().ignore();
          }),
        );
      }
    }
    try {
      await session.execute();
    } finally {
      try {
        await session.cleanup();
      } finally {
        for (final subscription in signals) {
          await subscription.cancel();
        }
      }
    }
    return report.finish();
  }
}

enum _Stage {
  preflight,
  build,
  planning,
  installation,
  idempotency,
  relocatedExecution,
  contention,
  shutdown,
  removal,
  repeatability,
}

const _responsibilities = {
  'storage.authorized_group',
  'storage.group_membership',
  'storage.shared_directory',
  'storage.shared_database',
  'storage.runtime_parent',
  'runtime.user_directory',
  'executable.bundle',
};

final class _InstallationRun {
  _InstallationRun(
    this._tasks,
    this._start,
    this._machine,
    this._report,
    this._retained_bundle,
    this._artifact_parent,
  );

  final DevTasks _tasks;
  final StartFlowChild _start;
  final MacOsAcceptanceMachine _machine;
  final FlowReport _report;
  final String? _retained_bundle;
  final Directory _artifact_parent;

  late InstallationEvidence _before;
  late String _bundle;
  late String _binary;
  late String _probe;
  FlowChild? _host;
  FlowStage? _host_stage;
  ResourceEvidence? _created_runtime;
  ResourceEvidence? _owned_lock;
  bool _lock_absent_at_launch = false;

  static const _conflict = RudraExitCode.host_conflict;
  static const _unavailable = RudraExitCode.host_unavailable;
  static const _installed = MacOsAcceptanceMachine.installed;
  static const _coordination = MacOsResourceLayout.installation_lock;

  bool get _authorized => _report.allow_system_changes;
  String get _runtime => _machine.runtime;
  String get _lock => _machine.lock;
  String get _endpoint => _machine.endpoint;

  Future<void> execute() async {
    await _stage(_Stage.preflight, _preflight);
    await _stage(_Stage.build, _build);
    await _stage(_Stage.planning, _plan);
    await _stage(_Stage.installation, _install);
    await _stage(_Stage.idempotency, _idempotency);
    await _stage(_Stage.relocatedExecution, _start_installed);
    await _stage(_Stage.contention, _contention);
    await _stage(_Stage.shutdown, _shutdown);
    await _stage(_Stage.removal, _remove);
    await _stage(_Stage.repeatability, _repeatability);
  }

  Future<void> _stage(_Stage name, Future<void> Function(FlowStage) action) =>
      _report.stage(name.name, (stage) async {
        if (_report.details.containsKey('interrupted_by')) {
          throw const FlowBlocked('Acceptance was interrupted.');
        }
        if (name.index >= _Stage.installation.index) _require_authorization();
        await action(stage);
      });

  Future<void> _preflight(FlowStage stage) async {
    try {
      await _machine.preflight(stage, authorized: _authorized);
      _report.details['intended_user'] = _machine.username;
      _report.details['intended_uid'] = _machine.uid;
      _before = await _machine.observe(stage, hash_files: false);
      _report.details['initial_resource_state'] = _before.fresh
          ? 'fresh'
          : 'existing_resources';
      if (!_authorized || _retained_bundle != null) {
        _use_bundle(
          _retained_bundle ?? '${_tasks.production_output.path}/bundle',
        );
        if (_machine.resource(_binary) == null) {
          throw FlowBlocked(
            _retained_bundle == null
                ? 'Build the production bundle with ./rudra build before previewing.'
                : 'The retained production executable is missing at $_binary.',
          );
        }
        _machine.check_bundle(stage, _bundle);
        _report.artifact = _bundle;
      }
      if (_authorized) {
        final sudo = await run_flow_process(
          _start,
          const FlowInvocation('/usr/bin/sudo', [
            '-n',
            '-v',
          ], separate_group: true),
          stage,
        );
        if (sudo.exitCode != 0) {
          throw const FlowBlocked(
            'Administrator authorization is unavailable. '
            'Run sudo -v in the same terminal before the authorized flow.',
          );
        }
        stage.check(
          'Noninteractive administrator authorization is available.',
          true,
        );
      }
    } on FlowBlocked {
      rethrow;
    } catch (error) {
      throw FlowBlocked(
        'Native environment preflight could not complete: $error',
      );
    }
  }

  Future<void> _build(FlowStage stage) async {
    if (!_authorized) {
      throw const FlowSkipped(
        'Read-only preview uses the existing production build.',
      );
    }
    if (_retained_bundle == null) {
      // macOS provides a private temporary area for the effective user.
      // A checkout ancestor such as the home directory can have an ACL
      // that makes it unsuitable as the source of an installation.
      final work = await _artifact_parent.createTemp('rudra-acceptance-');
      _use_bundle('${await work.resolveSymbolicLinks()}/production/bundle');
    }
    Future<ProcessResult> run(String executable, List<String> arguments) =>
        run_flow_process(
          _start,
          FlowInvocation(
            executable,
            arguments,
            timeout: const Duration(minutes: 8),
            separate_group: true,
            clean_environment: executable != Platform.resolvedExecutable,
          ),
          stage,
        );

    final status = _retained_bundle == null
        ? await _tasks.build(
            output_directory: Directory(_bundle).parent,
            run: run,
          )
        : await _tasks.verify_production_bundle(Directory(_bundle), run: run);
    _report.details['artifact_origin'] = _retained_bundle == null
        ? 'built_for_run'
        : 'explicit_retained_build';
    stage.check(
      'The production artifact passed build and help checks.',
      status == 0,
    );
    _machine.check_bundle(stage, _bundle);
    _report.artifact = _bundle;
    await _expect(
      stage,
      FlowInvocation(_binary, const ['flow', 'list']),
      RudraExitCode.invalid_usage,
      'The compiled CLI rejects the development flow command.',
    );
  }

  void _use_bundle(String bundle) {
    _bundle = bundle;
    _binary = '$bundle/${MacOsResourceLayout.executable_relative_path}';
    _report.details['expected_artifact'] = bundle;
  }

  Future<void> _plan(FlowStage stage) async {
    final InstallationEvidence initial;
    try {
      initial = await _machine.observe(stage);
    } on FileSystemException catch (error) {
      throw FlowBlocked(
        'Managed resources could not be read before planning: $error',
      );
    }
    final ProcessResult plan;
    try {
      plan = await _product(stage, _binary, 'plan');
    } finally {
      final after = await _machine.observe(stage);
      stage.check(
        'Planning preserved managed paths, identities, contents and authorization.',
        initial.same_as(after),
      );
    }
    _before = initial;
    final dispositions = _step_outcomes(plan);
    stage.check(
      'The production plan reports all seven native responsibilities.',
      _responsibilities.every(dispositions.containsKey),
    );

    _report.details['planned_responsibilities'] = dispositions;
    if (plan.exitCode == RudraExitCode.configuration_error.value &&
        dispositions.values.contains('blocked')) {
      _report.details['installation_state'] = 'incompatible_or_inaccessible';
      throw const FlowBlocked(
        'Production planning found incompatible or inaccessible resources. '
        'See the plan diagnostics in the report.',
      );
    }
    stage.check('The production plan can execute.', plan.exitCode == 0);
    stage.check(
      'Each planned step is satisfied or requires provisioning.',
      _responsibilities.every(
        (id) => ['change_required', 'satisfied'].contains(dispositions[id]),
      ),
    );
    _report.details['installation_state'] = _before.fresh
        ? 'fresh'
        : dispositions.values.every((value) => value == 'satisfied') &&
              _before.paths[_coordination] != null
        ? 'already_satisfied'
        : 'incomplete_installation';
  }

  Future<void> _install(FlowStage stage) async {
    _require_authorization();
    final result = await _product(stage, _binary, 'install', elevated: true);
    stage.check(
      'The compiled production installer succeeded.',
      result.exitCode == 0,
    );
    final installed = await _machine.observe(stage);
    await _machine.verify_provisioned(stage, installed);
    stage.check(
      'Provisioning preserved every pre-existing persistence file.',
      _retains_persistence(_before, installed),
    );

    if (_before.paths[_runtime] == null &&
        _step_outcomes(result)['runtime.user_directory'] == 'applied' &&
        installed.paths[_lock] == null &&
        installed.paths[_endpoint] == null) {
      _created_runtime = installed.paths[_runtime];
    }
    _report.details['runtime_creation_confirmed'] = _created_runtime != null;
  }

  Future<void> _idempotency(FlowStage stage) async {
    await _verify(stage);
    final before = await _machine.observe(stage);
    final second = await _product(stage, _installed, 'install', elevated: true);
    stage.check('Repeating installation succeeded.', second.exitCode == 0);
    stage.check(
      'Every repeated-install contribution reported unchanged.',
      _responsibilities.every(
        (id) => _step_outcomes(second)[id] == 'unchanged',
      ),
    );
    final after = await _machine.observe(stage);
    stage.check(
      'Repeating installation preserved resource identities and file contents.',
      before.same_as(after),
    );
    await _verify(stage);
  }

  Future<void> _start_installed(FlowStage stage) async {
    _require_authorization();
    stage.check(
      'No endpoint exists before starting the owned host.',
      _machine.resource(_endpoint) == null,
    );
    _lock_absent_at_launch = _machine.resource(_lock) == null;
    _probe = (await Directory(
      '${_report.directory.path}/client-probe',
    ).create()).path;
    _host_stage = stage;
    final host = _host = await _start(_host_command, stage, 0);

    // The private socket gives a native readiness candidate. A successful
    // authenticated request confirms admission without parsing a banner.
    final readiness = Stopwatch()..start();
    const timeout = Duration(seconds: 30);
    var authenticated = false;
    while (readiness.elapsed < timeout && !host.exited) {
      if (_machine.resource(_endpoint) != null) {
        final client = await run_flow_process(
          _start,
          _client_command(timeout - readiness.elapsed),
          stage,
        );
        if (client.exitCode == 0 && !host.exited) {
          authenticated = true;
          break;
        }
        if (client.exitCode != _unavailable.value) {
          stage.check(
            'The installed CLI receives an authenticated response.',
            false,
          );
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    stage.check(
      'The installed host admitted an authenticated CLI request within the deadline.',
      authenticated && readiness.elapsed < timeout && !host.exited,
    );
    await _machine.verify_endpoint(stage);
    _owned_lock = _machine.resource(_lock);

    final files = await _expect(
      stage,
      FlowInvocation('/usr/sbin/lsof', ['-a', '-p', '${host.pid}', '-Ffn']),
      RudraExitCode.success,
      'The owned host process exposes its native file descriptors and mapped images.',
    );
    var mapped_image = false;
    var sqlite_loaded = false;
    var lock_open = false;
    for (final line in (files.stdout as String).split('\n')) {
      if (line.startsWith('f')) mapped_image = line == 'ftxt';
      if (line == 'n${MacOsAcceptanceMachine.installed_library}' &&
          mapped_image) {
        sqlite_loaded = true;
      }
      if (line == 'n$_lock' && !mapped_image) lock_open = true;
    }
    stage.check(
      'The relocated host loaded the installed SQLite dylib.',
      sqlite_loaded,
    );
    stage.check(
      'The owned host process opened the observed per-user lock.',
      lock_open,
    );
    stage.check('The owned host is still running.', !host.exited);
  }

  Future<void> _contention(FlowStage stage) async {
    stage.check(
      'The owned foreground host is active before contention probes.',
      !_host!.exited && _machine.resource(_endpoint) != null,
    );
    for (final operation in ['install', 'uninstall']) {
      final result = await _product(
        stage,
        _installed,
        operation,
        elevated: true,
        expected: _conflict,
      );
      stage.check(
        'A live host blocks $operation with exit 75.',
        result.exitCode == _conflict.value,
      );
    }
    await _expect(
      stage,
      _host_command,
      _conflict,
      'A competing host for the same user exits 75.',
    );
    await _expect(
      stage,
      _client_command(),
      RudraExitCode.success,
      'The original host still answers authenticated requests.',
    );
    stage.check('The original child remained running.', !_host!.exited);
  }

  Future<void> _shutdown(FlowStage stage) async {
    stage.check('The owned host is active before SIGTERM.', !_host!.exited);
    final stop = await _stop_host();
    stage.check(
      'The host exited successfully after SIGTERM.',
      !stop.forced && stop.result.exitCode == 0,
    );
    stage.check(
      'The listener disposed of its endpoint.',
      _machine.resource(_endpoint) == null,
    );
    stage.check(
      'The per-user lock is released.',
      _machine.lock_available(_lock),
    );
    stage.check(
      'The machine-wide lock is released.',
      _machine.lock_available(_coordination),
    );
    await _expect(
      stage,
      _client_command(),
      _unavailable,
      'The CLI observes that the native host is unavailable after shutdown.',
    );
  }

  Future<void> _remove(FlowStage stage) async {
    final before = await _machine.observe(stage);
    if (!may_remove_runtime(
      created: _created_runtime,
      current: before.paths[_runtime],
      lock_absent_at_launch: _lock_absent_at_launch,
      owned_lock: _owned_lock,
      current_lock: before.paths[_lock],
      endpoint_absent: before.paths[_endpoint] == null,
    )) {
      throw const FlowSkipped(
        'Cannot prove this run created the runtime and its ownership lock.',
      );
    }

    const database = MacOsResourceLayout.database_path;
    stage.check(
      'The host left real WAL and SHM files for the retention check.',
      before.paths['$database-wal']?.digest != null &&
          before.paths['$database-shm']?.digest != null,
    );

    final removed = await _product(
      stage,
      _installed,
      'uninstall',
      elevated: true,
    );
    stage.check('Ordinary uninstallation succeeded.', removed.exitCode == 0);
    final after = await _machine.observe(stage);
    stage.check(
      'Only the intended user runtime and lock were removed.',
      _machine.private_paths.every((path) => after.paths[path] == null),
    );
    stage.check(
      'Uninstallation retained executable, authorization, shared storage, '
      'database bytes, recovery files and coordination.',
      before.same_as(after, except: _machine.private_paths),
    );

    final reinstalled = await _product(
      stage,
      _installed,
      'install',
      elevated: true,
    );
    stage.check('Reinstallation also succeeded.', reinstalled.exitCode == 0);
    final restored = await _machine.observe(stage);
    stage.check(
      'Reinstallation retained the shared resources and persistence.',
      before.same_as(restored, except: _machine.private_paths),
    );
    await _machine.verify_provisioned(stage, restored);
    await _verify(stage);
  }

  Future<void> _repeatability(FlowStage stage) async {
    await _verify(stage);
    stage.check(
      'The final installation is satisfied and the endpoint is absent.',
      _machine.resource(_endpoint) == null,
    );
    _report.details['final_installation_state'] = 'already_satisfied';
  }

  Future<void> _verify(FlowStage stage) async {
    final result = await _product(stage, _installed, 'verify');
    stage.check(
      'The installed CLI verified resources against the original source bundle.',
      result.exitCode == 0,
    );
  }

  Future<ProcessResult> _product(
    FlowStage stage,
    String executable,
    String operation, {
    bool elevated = false,
    RudraExitCode expected = RudraExitCode.success,
  }) async {
    final arguments = [
      'host',
      operation,
      '--user',
      _machine.username,
      if (operation != 'uninstall') ...['--bundle', _bundle],
    ];
    if (elevated) _require_authorization();
    final result = await run_flow_process(
      _start,
      FlowInvocation(
        elevated ? '/usr/bin/sudo' : executable,
        elevated ? ['-n', '--', executable, ...arguments] : arguments,
        separate_group: elevated,
        timeout: const Duration(minutes: 2),
      ),
      stage,
      expected: expected.value,
    );
    if (elevated && result.exitCode == 1) {
      throw const FlowBlocked(
        'sudo could not authorize the production operation. '
        'See the administrator diagnostics in the report.',
      );
    }
    if (elevated &&
        expected == RudraExitCode.success &&
        result.exitCode == _conflict.value) {
      throw const FlowBlocked(
        'Another native host or installer acquired ownership.',
      );
    }
    return result;
  }

  FlowInvocation get _host_command => const FlowInvocation(_installed, [
    'host',
    'start',
    '--foreground',
  ], private_umask: true);

  FlowInvocation _client_command([
    Duration timeout = const Duration(seconds: 15),
  ]) => FlowInvocation(_installed, ['ls', _probe], timeout: timeout);

  Future<ProcessResult> _expect(
    FlowStage stage,
    FlowInvocation invocation,
    RudraExitCode expected,
    String description,
  ) async {
    final result = await run_flow_process(
      _start,
      invocation,
      stage,
      expected: expected.value,
    );
    stage.check(description, result.exitCode == expected.value);
    return result;
  }

  void _require_authorization() {
    if (!_authorized) {
      throw const FlowSkipped('Requires --allow-system-changes.');
    }
  }

  Future<({ProcessResult result, bool forced})> _stop_host() async {
    final host = _host!;
    try {
      final stopped = await host.stop();
      _report.cleanup.add({
        'pid': host.pid,
        'status': stopped.forced || stopped.result.exitCode != 0
            ? FlowStatus.failed.name
            : FlowStatus.passed.name,
        'forced': stopped.forced,
        'observed_exit_status': stopped.result.exitCode,
      });
      return stopped;
    } catch (error) {
      _report.cleanup.add({
        'pid': host.pid,
        'status': FlowStatus.failed.name,
        'reason': error.toString(),
      });
      rethrow;
    } finally {
      _host = null;
    }
  }

  Future<void> cleanup() async {
    if (_host == null) return;
    try {
      await _stop_host();
      _host_stage!.assertions.add({
        'description': 'The acceptance child endpoint is absent after cleanup.',
        'passed': _machine.resource(_endpoint) == null,
      });
      if (_machine.resource(_endpoint) != null) {
        _report.cleanup.add({
          'status': FlowStatus.failed.name,
          'reason': 'The native endpoint remains after bounded cleanup.',
        });
      }
    } catch (error) {
      _report.cleanup.add({
        'status': FlowStatus.failed.name,
        'reason': error.toString(),
      });
    }
  }
}

// The existing CLI presents structured step identifiers and enum names
// as single lines. The flow does not interpret free-form descriptions.
Map<String, String> _step_outcomes(ProcessResult result) => {
  for (final line in (result.stdout as String).split('\n'))
    if (_responsibilities.contains(line.split(': ').first) &&
        line.split(': ').length == 2)
      line.split(': ').first: line.split(': ').last,
};

bool _retains_persistence(
  InstallationEvidence before,
  InstallationEvidence after,
) {
  const database = MacOsResourceLayout.database_path;
  return [
    database,
    '$database-wal',
    '$database-shm',
    '$database-journal',
  ].every(
    (path) =>
        before.paths[path] == null || before.paths[path] == after.paths[path],
  );
}

/// Requires both provisioning and lifecycle evidence before any removal.
bool may_remove_runtime({
  required ResourceEvidence? created,
  required ResourceEvidence? current,
  required bool lock_absent_at_launch,
  required ResourceEvidence? owned_lock,
  required ResourceEvidence? current_lock,
  required bool endpoint_absent,
}) =>
    created != null &&
    created == current &&
    lock_absent_at_launch &&
    owned_lock != null &&
    owned_lock == current_lock &&
    endpoint_absent;
