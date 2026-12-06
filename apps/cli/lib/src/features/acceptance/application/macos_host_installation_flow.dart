import 'dart:async';
import 'dart:io';

import 'package:rudra_cli/rudra_cli.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';

import '../../dev_tools/application/dev_tasks.dart';
import 'flow_processes.dart';
import 'flow_report.dart';
import 'macos_acceptance_machine.dart';

/// User-selected native acceptance contract.
///
/// The fresh-install scenario requires an initially absent installation.
/// The existing-installation scenario verifies changes against its initial
/// resource state.
enum MacOsAcceptanceScenario {
  /// Provisions, removes and reinstalls a run-created private runtime.
  freshInstallation('fresh-installation'),

  /// Verifies and exercises an existing installation without uninstalling it.
  existingInstallation('existing-installation'),

  /// Exercises both machine removal scopes on an initially empty fixture.
  machineRemoval('machine-removal');

  /// Associates the scenario with its stable command and report value.
  const MacOsAcceptanceScenario(this.option);

  /// Exact value accepted by `--scenario` and recorded in JSON.
  final String option;
}

/// Runs the installed production CLI on the intended macOS account.
///
/// Select the scenario and supply the intended macOS account and isolated
/// acceptance run directory. Preview stages can gather evidence before any
/// explicitly authorized system changes.
///
/// Run this preview from a checkout with a built production bundle as the
/// intended non-root macOS user. The flow writes a local report.
///
/// Example:
/// ```dart
/// final tasks = DevTasks(Directory.current, command_contributions: () => []);
/// final flow = MacOsHostInstallationFlow(tasks);
/// final status = await flow.run(
///   scenario: MacOsAcceptanceScenario.freshInstallation,
///   allow_system_changes: false,
///   output: stdout,
/// );
/// ```
final class MacOsHostInstallationFlow {
  /// Creates an inactive runner using the checkout and build tasks in [_tasks].
  ///
  /// [start] and [machine] can supply isolated subprocesses and observations.
  /// For example, run with [MacOsAcceptanceScenario.existingInstallation],
  /// an explicit bundle and authorization to test an existing installation.
  MacOsHostInstallationFlow(
    this._tasks, {
    StartFlowChild? start,
    MacOsAcceptanceMachine? machine,
  }) : _start = start,
       _machine = machine;

  /// Identifier registered in the development command tree.
  static const id = 'macos-host-installation';

  /// Repository location and ordinary production build capability.
  final DevTasks _tasks;

  /// Subprocess override supplied by isolated tests.
  final StartFlowChild? _start;

  /// Observation override supplied by isolated tests.
  final MacOsAcceptanceMachine? _machine;

  /// Executes [scenario] and writes JSON evidence beneath the checkout.
  ///
  /// [allow_system_changes] authorizes product mutations and host startup.
  /// [bundle] supplies an existing compiled source for comparison.
  /// [retain_in] selects an existing trusted durable parent for a new build
  /// or an explicitly requested copy. [output] receives terminal summaries.
  ///
  /// Returns 0 for a completed authorized scenario, 70 for a failure, or 78
  /// for a blocked or incomplete run. Report I/O failures propagate after
  /// owned host cleanup.
  Future<int> run({
    required MacOsAcceptanceScenario scenario,
    required bool allow_system_changes,
    String? bundle,
    String? retain_in,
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
      scenario: scenario.option,
      directory: directory,
      allow_system_changes: allow_system_changes,
      stages: [
        for (final stage in _Stage.values)
          if (stage != _Stage.machineRemoval ||
              scenario == MacOsAcceptanceScenario.machineRemoval)
            stage.name,
      ],
      excluded_stages: {
        if (scenario == MacOsAcceptanceScenario.existingInstallation) ...{
          _Stage.removal.name: 'Regression preserves the pre-existing runtime.',
          _Stage.managedLifecycle.name:
              'Regression preserves the pre-existing login configuration.',
        },
      },
      output: output,
    );
    final session = _InstallationRun(
      _tasks,
      start,
      _machine ?? MacOsAcceptanceMachine(start),
      report,
      scenario,
      bundle,
      retain_in,
    );

    output.writeln(
      'Run $id (${scenario.option}) as the intended non-root macOS user.',
    );
    if (!allow_system_changes) {
      output.writeln(
        retain_in == null
            ? 'Read-only preview inspects the bundle and runs host plan.'
            : 'Preview retains the supplied bundle locally and runs read-only host plan.',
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

/// Stable stages shared by both macOS scenario reports.
enum _Stage {
  /// Validate host identity, surroundings, source selection and authorization.
  preflight,

  /// Build, verify or explicitly retain the production artifact.
  build,

  /// Check production installer disposition without changing its resources.
  planning,

  /// Provision a fresh runtime or verify an existing installation.
  installation,

  /// Repeat installation and compare resource evidence.
  idempotency,

  /// Start the installed CLI host and prove authenticated admission.
  relocatedExecution,

  /// Exercise competing product operations allowed by the scenario.
  contention,

  /// Verify graceful termination and release of native ownership.
  shutdown,

  /// Remove and reinstall a proven run-created runtime in the fresh scenario.
  removal,

  /// Confirm final installation state and artifact integrity.
  repeatability,

  /// Exercise managed startup, shutdown and automatic login on a fresh user.
  managedLifecycle,

  /// Preserve data, purge it, and verify an empty final native inventory.
  machineRemoval,
}

/// Stable production installer step identifiers expected in plan and results.
const _responsibilities = {
  'storage.authorized_group',
  'storage.group_membership',
  'storage.shared_directory',
  'storage.shared_database',
  'storage.runtime_parent',
  'runtime.user_directory',
  'executable.bundle',
};

const _removal_responsibilities = {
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
};

/// Owns the ordered stages and the foreground host of a single run.
///
/// The fresh scenario can remove only a runtime proven to come from the run.
/// Regression requires an already satisfied installation and has no uninstall
/// operation. Any stage failure is followed by owned child cleanup.
final class _InstallationRun {
  /// Retains build [_tasks], subprocess [_start], native [_machine] and [_report].
  ///
  /// [_scenario] controls the stage requirements. [_input_bundle] is the
  /// explicit compiled source, and [_retain_in] authorizes local retention.
  _InstallationRun(
    this._tasks,
    this._start,
    this._machine,
    this._report,
    this._scenario,
    this._input_bundle,
    this._retain_in,
  );

  /// Development build and verification capability for this run.
  final DevTasks _tasks;

  /// Starts and records both short commands and the managed host.
  final StartFlowChild _start;

  /// Read-only native evidence for the intended macOS identity.
  final MacOsAcceptanceMachine _machine;

  /// Ordered report and terminal evidence owned by this run.
  final FlowReport _report;

  /// Caller-selected requirements for installation and contention.
  final MacOsAcceptanceScenario _scenario;

  /// Explicit compiled source, or null when selecting the checkout build.
  final String? _input_bundle;

  /// Trusted durable parent chosen for local build output or a copy.
  final String? _retain_in;

  /// Pre-installation snapshot, finalized just before production planning.
  late InstallationEvidence _before;

  /// Canonical source supplied to planning, mutation and verification.
  late String _bundle;

  /// Executable within the selected source bundle.
  late String _binary;

  /// Empty run-owned directory read by the authenticated client.
  late String _probe;

  /// Owned foreground process from spawn until disposal.
  FlowChild? _host;

  /// Stage that records diagnostics for the foreground child.
  FlowStage? _host_stage;

  /// Identity of the private runtime proven to be created by installation.
  ResourceEvidence? _created_runtime;

  /// Validated lock opened by the child, used to guard deliberate removal.
  ResourceEvidence? _owned_lock;

  /// Whether the child started without a pre-existing ownership lock.
  bool _lock_absent_at_launch = false;

  /// Product exit status for incompatible ownership.
  static const _conflict = RudraExitCode.host_conflict;

  /// Product exit status for an unavailable authenticated host.
  static const _unavailable = RudraExitCode.host_unavailable;

  /// Canonical installed product executable used for relocation checks.
  static const _installed = MacOsAcceptanceMachine.installed;

  /// Machine-wide lock tested for availability after shutdown.
  static const _coordination = MacOsResourceLayout.installation_lock;

  /// Whether the invocation opted in to production operations.
  bool get _authorized => _report.allow_system_changes;

  /// Whether the run is bound by existing-installation requirements.
  bool get _machine_removal =>
      _scenario == MacOsAcceptanceScenario.machineRemoval;

  bool get _regression =>
      _scenario == MacOsAcceptanceScenario.existingInstallation;

  /// Private runtime of the intended user.
  String get _runtime => _machine.runtime;

  /// Per-user lock in the private runtime.
  String get _lock => _machine.lock;

  /// Native authenticated endpoint in the private runtime.
  String get _endpoint => _machine.endpoint;

  /// Runs the declared stages in order until a report outcome stops progress.
  /// The caller still owns cleanup and final classification.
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
    await _stage(_Stage.managedLifecycle, _managed_lifecycle);
    if (_machine_removal) await _stage(_Stage.machineRemoval, _remove_machine);
  }

  /// Runs [action] for [name] through authorization, interruption and reporting.
  Future<void> _stage(_Stage name, Future<void> Function(FlowStage) action) =>
      _report.stage(name.name, (stage) async {
        if (_report.details.containsKey('interrupted_by')) {
          throw const FlowBlocked('Acceptance was interrupted.');
        }
        if (name.index >= _Stage.installation.index) _require_authorization();
        await action(stage);
      });

  /// Records [stage] observations and blocks on unsuitable native prerequisites.
  ///
  /// Source validation precedes executing a supplied bundle. Cached sudo is
  /// checked only for an explicitly authorized scenario.
  Future<void> _preflight(FlowStage stage) async {
    try {
      await _machine.preflight(stage, authorized: _authorized);
      _report.details['intended_user'] = _machine.username;
      _report.details['intended_uid'] = _machine.uid;
      _before = await _machine.observe(stage, hash_files: false);
      _report.details['initial_resource_state'] = _before.fresh
          ? 'fresh'
          : 'existing_resources';
      if (_regression && _input_bundle == null) {
        throw const FlowBlocked(
          'Existing installation regression requires an explicit source bundle.',
        );
      }
      if (_retain_in case final parent?) {
        _machine.validate_artifact_parent(parent);
        if (_input_bundle case final source?) {
          if (parent == source || parent.startsWith('$source/')) {
            throw const FlowBlocked(
              'Retention must be outside the supplied bundle.',
            );
          }
        } else if (!_authorized) {
          throw const FlowBlocked(
            'A preview can only retain an existing bundle.',
          );
        }
      }
      if (!_authorized || _input_bundle != null) {
        _use_bundle(
          _input_bundle ??
              _tasks.production_bundle(_tasks.production_output).path,
        );
        if (_machine.resource(_binary) == null) {
          throw FlowBlocked(
            _input_bundle == null
                ? 'Build the production bundle with ./rudra build before previewing.'
                : 'The supplied production executable is missing at $_binary.',
          );
        }
        _machine.check_bundle(stage, _bundle);
        await _record_artifact(
          _input_bundle == null ? 'checkout_build' : 'explicit_bundle',
        );
      } else if (_retain_in == null) {
        throw const FlowBlocked(
          'Supply --retain-in to build a durable artifact.',
        );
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

  /// Compiles or verifies a production bundle and records [stage] evidence.
  ///
  /// Explicit retention allocates a unique child. Copy evidence must match
  /// the original fingerprint before the retained copy is executed.
  Future<void> _build(FlowStage stage) async {
    if (!_authorized && _retain_in == null) {
      throw const FlowSkipped(
        'Read-only preview uses the existing production build.',
      );
    }
    if (_retain_in case final parent?) {
      // Each build gets its own output because Dart replaces that directory.
      // A copy likewise receives a new path that cannot replace older builds.
      _machine.validate_artifact_parent(parent);
      final retained = await Directory(parent).createTemp('rudra-acceptance-');
      _report.details['artifact_retention_root'] = parent;
      _use_bundle(
        _input_bundle == null
            ? _tasks.production_bundle(retained).path
            : '${retained.path}/${MacOsResourceLayout.bundle_name}',
      );
      if (_input_bundle case final source?) {
        final original = _report.artifact_entries!;
        await _expect(
          stage,
          FlowInvocation('/bin/cp', [
            '-pR',
            source,
            _bundle,
          ], separate_group: true),
          RudraExitCode.success,
          'The supplied bundle was copied into a new retention directory.',
        );
        final copied = await _machine.fingerprint_bundle(_bundle);
        stage.check(
          'The retained copy matches the supplied bundle layout and SHA-256 file digests.',
          _same_fingerprints(original, copied),
        );
        _report.artifact = _bundle;
        _report.artifact_entries = copied;
        _report.details['artifact_origin'] = 'retained_copy';
        _report.details['artifact_input'] = source;
      }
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

    final status = _input_bundle == null
        ? await _tasks.build(
            output_directory: Directory(_bundle).parent.parent,
            run: run,
          )
        : await _tasks.verify_production_bundle(Directory(_bundle), run: run);
    stage.check(
      'The production artifact passed command availability checks.',
      status == 0,
    );
    _machine.check_bundle(stage, _bundle);
    if (_input_bundle == null) await _record_artifact('retained_build');
    await _expect(
      stage,
      FlowInvocation(_binary, const ['flow', 'list']),
      RudraExitCode.invalid_usage,
      'The compiled CLI rejects the development flow command.',
    );
  }

  /// Selects [bundle] as the intended source for subsequent checks.
  void _use_bundle(String bundle) {
    _bundle = bundle;
    _binary = '$bundle/${MacOsResourceLayout.executable_relative_path}';
    _report.details['expected_artifact'] = bundle;
  }

  /// Records the trusted source path and file digests used by later stages.
  Future<void> _record_artifact(String origin) async {
    _report.artifact_entries = await _machine.fingerprint_bundle(_bundle);
    _report.artifact = _bundle;
    _report.details['artifact_origin'] = origin;
  }

  /// Verifies production planning and classifies initial installation state.
  ///
  /// [stage] records native before and after observations. An incompatible
  /// source or installation outside the selected scenario blocks execution.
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
    final already_satisfied =
        dispositions.values.every((value) => value == 'satisfied') &&
        _before.paths[_coordination] != null;
    _report.details['installation_state'] = _before.fresh
        ? 'fresh'
        : already_satisfied
        ? 'already_satisfied'
        : 'incomplete_installation';
    if (_regression && !already_satisfied) {
      throw const FlowBlocked(
        'Regression requires an already satisfied, source-equivalent installation.',
      );
    }
    if (_machine_removal) {
      if (!_before.fresh) {
        throw const FlowBlocked(
          'Machine removal acceptance requires an empty disposable installation.',
        );
      }
      if (_authorized) await _require_empty_removal_plan(stage);
    }
    if (!_regression &&
        (_before.paths[_runtime] != null ||
            _before.paths[_machine.service_lock] != null)) {
      throw const FlowBlocked(
        'Fresh installation requires an absent private runtime and service lock. '
        'Select existing-installation to verify a pre-existing runtime.',
      );
    }
  }

  /// Records provisioning or existing resource verification in [stage].
  ///
  /// Fresh execution requires the installer to establish a run-owned runtime
  /// and retain any pre-existing persistence.
  Future<void> _install(FlowStage stage) async {
    _require_authorization();
    if (_regression) {
      await _machine.verify_provisioned(stage, _before);
      return;
    }
    if (_before.paths[_installed] != null) {
      await _require_login_absent(stage);
    }
    final result = await _product(stage, _binary, 'install', elevated: true);
    stage.check(
      'The compiled production installer succeeded.',
      result.exitCode == 0,
    );
    final installed = await _machine.observe(stage);
    await _machine.verify_provisioned(stage, installed);
    await _require_login_absent(stage);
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
    if (_created_runtime == null) {
      throw const FlowBlocked(
        'The installer could not establish a run-created private runtime.',
      );
    }
  }

  /// Tests an already satisfied install and records status and before/after
  /// resource evidence in [stage]. An unexpected change fails acceptance.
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

  /// Starts the installed host in [stage] and takes ownership of cleanup.
  ///
  /// Checks native endpoint admission, authenticated CLI execution, the
  /// mapped SQLite library and the file descriptor for the ownership lock.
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

  /// Checks ownership conflicts in [stage] while the owned host runs.
  ///
  /// Fresh execution also probes uninstall. The regression contract uses
  /// competing install and same-user host startup to protect the existing runtime.
  Future<void> _contention(FlowStage stage) async {
    stage.check(
      'The owned foreground host is active before contention probes.',
      !_host!.exited && _machine.resource(_endpoint) != null,
    );
    // If the owned host exits between probes, uninstall could reach mutation.
    // Run that probe only in the scenario with a run-created runtime.
    for (final operation in [
      'install',
      if (_created_runtime != null) 'uninstall',
    ]) {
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
    final stop = await _expect(
      stage,
      const FlowInvocation(_installed, ['host', 'stop']),
      RudraExitCode.software_error,
      'Managed shutdown refuses independent foreground execution.',
    );
    stage.check(
      'Managed shutdown identifies the foreground host.',
      stop.stderr.toString().contains('running in the foreground'),
    );
    await _expect(
      stage,
      _client_command(),
      RudraExitCode.success,
      'The original host still answers authenticated requests.',
    );
    stage.check('The original child remained running.', !_host!.exited);
  }

  /// Stops the owned child and checks graceful exit, endpoint disposal and
  /// release of both locks in [stage].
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

  /// Uses [stage] to verify run-owned removal and retention before reinstalling.
  ///
  /// Loss of runtime or lock provenance skips this required fresh stage.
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
    await _require_login_absent(stage);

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

  /// Confirms no registration through the installed app's public native API.
  ///
  /// This check does not establish process availability. A pre-existing
  /// registration blocks the fresh scenario so it can be preserved.
  Future<void> _require_login_absent(FlowStage stage) async {
    if (!await _login_absent(stage)) {
      throw const FlowBlocked(
        'The intended account already has a Rudra login registration.',
      );
    }
    stage.check('Service Management reports no bundled registration.', true);
  }

  /// Reads the adapter's status field for [stage], independently of IPC.
  Future<String> _login_status(FlowStage stage) async {
    final result = await _expect(
      stage,
      const FlowInvocation(_installed, ['_host-login', 'status']),
      RudraExitCode.success,
      'The installed app reports Service Management status.',
    );
    return result.stdout.toString().trim();
  }

  /// Recognizes both native absence statuses after bundle verification.
  Future<bool> _login_absent(FlowStage stage) async {
    final status = await _login_status(stage);
    return status == 'not_registered' || status == 'not_found';
  }

  /// Exercises the signed product on the newly provisioned acceptance user.
  ///
  /// The runner closes stdin, which declines the optional login prompt.
  /// Restore the initial inactive, unregistered state even if a check fails.
  Future<void> _managed_lifecycle(FlowStage stage) async {
    await _require_login_absent(stage);
    stage.check(
      'There is no endpoint before managed startup.',
      _machine.resource(_endpoint) == null,
    );
    Future<ProcessResult> command(
      List<String> arguments,
      String description, {
      RudraExitCode expected = RudraExitCode.success,
    }) => _expect(
      stage,
      FlowInvocation(_installed, ['host', ...arguments]),
      expected,
      description,
    );

    var started = false;
    var login_attempted = false;
    try {
      started = true;
      final start = await command([
        'start',
      ], 'Explicit managed startup succeeded.');
      stage.check(
        'Startup offered optional automatic login.',
        start.stdout.toString().contains('Start Rudra automatically'),
      );
      await _require_login_absent(stage);
      await command(['start'], 'Repeated startup reused the existing host.');
      await _expect(
        stage,
        _client_command(),
        RudraExitCode.success,
        'The managed host answers authenticated requests.',
      );

      login_attempted = true;
      await command([
        'login',
        'enable',
      ], 'Login enable succeeded while the host was active.');
      final status = await _login_status(stage);
      if (status == 'requires_approval') {
        throw const FlowBlocked(
          'macOS requires System Settings approval for the test registration.',
        );
      }
      stage.check(
        'Service Management reports eligible registration.',
        status == 'enabled',
      );
      await command(['login', 'enable'], 'Repeated login enable succeeded.');
      final refused = await command(
        ['login', 'disable'],
        'Login disable refused to change the active host registration.',
        expected: RudraExitCode.software_error,
      );
      stage.check(
        'Login disable instructs the user to stop the host.',
        refused.stderr.toString().contains('Stop it before disabling'),
      );
      await _expect(
        stage,
        _client_command(),
        RudraExitCode.success,
        'The host still answers after both login operations.',
      );

      await command(['stop'], 'Explicit managed shutdown succeeded.');
      await command(['stop'], 'Repeated managed shutdown succeeded.');
      started = false;
      stage.check(
        'Explicit stop preserved login eligibility.',
        await _login_status(stage) == 'enabled',
      );
      await _expect(
        stage,
        _client_command(),
        _unavailable,
        'The host remains unavailable after stopping with login enabled.',
      );
      await command([
        'login',
        'disable',
      ], 'Login disable succeeded after shutdown.');
      await command(['login', 'disable'], 'Repeated login disable succeeded.');
      await _require_login_absent(stage);
      login_attempted = false;
    } finally {
      if (started)
        await command(['stop'], 'Cleanup confirmed managed shutdown.');
      if (login_attempted) {
        await command(['login', 'disable'], 'Cleanup restored login absence.');
      }
    }
  }

  Future<ProcessResult> _machine_command(
    FlowStage stage,
    List<String> arguments, {
    String? input,
  }) async {
    _require_authorization();
    return _expect(
      stage,
      FlowInvocation(
        '/usr/bin/sudo',
        ['-n', '--', _binary, 'host', ...arguments],
        separate_group: true,
        standard_input: input,
        timeout: const Duration(minutes: 2),
      ),
      RudraExitCode.success,
      'Production ${arguments.join(' ')} succeeded.',
    );
  }

  Future<void> _require_empty_removal_plan(FlowStage stage) async {
    final result = await _machine_command(stage, [
      'plan',
      '--uninstall',
      '--all',
      '--purge',
    ]);
    final inventory = result.stdout.toString().split('\n');
    stage.check(
      'The purge inventory confirms absence across all managed responsibilities.',
      inventory.contains('Resources satisfied: true') &&
          _removal_responsibilities.every(
            (id) => inventory.any((line) => line.startsWith('$id: satisfied')),
          ),
    );
  }

  Future<void> _remove_machine(FlowStage stage) async {
    await _expect(
      stage,
      const FlowInvocation(_installed, ['host', 'login', 'enable']),
      RudraExitCode.success,
      'Configured login registration for the disposable user.',
    );
    await _expect(
      stage,
      const FlowInvocation(_installed, ['host', 'stop']),
      RudraExitCode.success,
      'The disposable host is inactive before machine removal.',
    );
    final before = await _machine.observe(stage);
    final declined = await _machine_command(stage, [
      'uninstall',
      '--all',
      '--purge',
    ], input: 'no\n');
    stage.check(
      'Purge explicitly declined.',
      declined.stdout.toString().contains('Rudra purge declined.'),
    );
    stage.check(
      'Declining leaves managed resources unchanged.',
      before.same_as(await _machine.observe(stage)),
    );

    await _machine_command(stage, ['uninstall', '--all']);
    final retained = await _machine.observe(stage);
    const database = MacOsResourceLayout.database_path;
    stage.check(
      'Machine removal preserves the database, WAL, SHM and authorization.',
      [database, '$database-wal', '$database-shm'].every(
            (path) =>
                before.paths[path]?.digest != null &&
                retained.paths[path] == before.paths[path],
          ) &&
          retained.group == before.group &&
          retained.member == before.member,
    );
    stage.check(
      'Machine removal retires the app, runtimes and installer coordination.',
      retained.paths[MacOsResourceLayout.bundle_directory] == null &&
          retained.paths[MacOsResourceLayout.runtime_directory] == null &&
          retained.paths[_coordination] == null,
    );
    await _machine_command(stage, ['uninstall', '--all']);

    Future<void> purge() async {
      await _machine_command(stage, [
        'uninstall',
        '--all',
        '--purge',
      ], input: 'yes\n');
      final after = await _machine.observe(stage);
      stage.check(
        'Native filesystem and group observations confirm a fresh machine.',
        after.fresh,
      );
      await _require_empty_removal_plan(stage);
    }

    await purge();
    await purge();
    final reinstalled = await _product(
      stage,
      _binary,
      'install',
      elevated: true,
    );
    stage.check(
      'Fresh installation succeeds after full purge.',
      reinstalled.exitCode == 0,
    );
    await _verify(stage);
    await purge();
    _report.details['final_installation_state'] = 'purged';
  }

  /// Records final verification and compares the artifact fingerprints.
  ///
  /// [stage] also checks private runtime and durable SQLite resource
  /// preservation when the selected scenario is regression.
  Future<void> _repeatability(FlowStage stage) async {
    await _verify(stage);
    stage.check(
      'The final installation is satisfied and the endpoint is absent.',
      _machine.resource(_endpoint) == null,
    );
    if (_regression) {
      final after = await _machine.observe(stage);
      // The host can create an ownership lock and update SQLite's transient
      // shared-memory index. Compare pre-existing runtime and durable bytes.
      stage.check(
        'Regression preserved installed resources, private runtime and durable SQLite contents.',
        _before.same_as(
          after,
          except: {
            if (_before.paths[_lock] == null) _lock,
            if (_before.paths[_machine.service_lock] == null)
              _machine.service_lock,
            '${MacOsResourceLayout.database_path}-shm',
          },
        ),
      );
    }
    stage.check(
      'The acceptance source kept its recorded layout and SHA-256 file digests.',
      _same_fingerprints(
        _report.artifact_entries!,
        await _machine.fingerprint_bundle(_bundle),
      ),
    );
    _report.details['final_installation_state'] = 'already_satisfied';
  }

  /// Runs read-only verification from the installed executable for [stage].
  /// The explicitly selected source provides the reference bytes.
  Future<void> _verify(FlowStage stage) async {
    final result = await _product(stage, _installed, 'verify');
    stage.check(
      'The installed CLI verified resources against the original source bundle.',
      result.exitCode == 0,
    );
  }

  /// Runs [operation] from [executable] and records its result in [stage].
  ///
  /// [elevated] selects noninteractive sudo, guarded by authorization.
  /// [expected] distinguishes contention probes from ordinary commands.
  /// Authorization and native ownership blockers propagate separately.
  Future<ProcessResult> _product(
    FlowStage stage,
    String executable,
    String operation, {
    bool elevated = false,
    RudraExitCode expected = RudraExitCode.success,
  }) async {
    if (_regression && operation == 'uninstall') {
      throw StateError('The regression scenario cannot invoke uninstall.');
    }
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

  /// Foreground host request with the shared SQLite file creation mask.
  FlowInvocation get _host_command => const FlowInvocation(_installed, [
    'host',
    'start',
    '--foreground',
  ], private_umask: true);

  /// Reads the empty probe directory through native authenticated admission.
  /// [timeout] allows a probe to share the host readiness deadline.
  FlowInvocation _client_command([
    Duration timeout = const Duration(seconds: 15),
  ]) => FlowInvocation(_installed, ['ls', _probe], timeout: timeout);

  /// Runs [invocation], recording [description] in [stage] against [expected].
  /// Returns the result on a match and raises a stage failure otherwise.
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

  /// Skips a production stage unless the invocation explicitly authorized it.
  void _require_authorization() {
    if (!_authorized) {
      throw const FlowSkipped('Requires --allow-system-changes.');
    }
  }

  /// Stops only the owned host, records disposal evidence and clears ownership.
  /// Propagates an unconfirmed stop so the run cannot pass.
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

  /// Disposes any still-owned host after the stage sequence.
  ///
  /// Records failures and a leftover endpoint as cleanup evidence.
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

/// Extracts step identifiers and enum names from the compiled CLI [result].
///
/// Free-form descriptions remain diagnostic evidence only.
Map<String, String> _step_outcomes(ProcessResult result) => {
  for (final line in (result.stdout as String).split('\n'))
    if (_responsibilities.contains(line.split(': ').first) &&
        line.split(': ').length == 2)
      line.split(': ').first: line.split(': ').last,
};

/// Checks that every persistence file present [before] has identical
/// evidence [after], while allowing fresh resources to be created.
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

/// Compares all hashed files and directory entries, including empty directories.
bool _same_fingerprints(
  Map<String, String?> before,
  Map<String, String?> after,
) =>
    before.length == after.length &&
    before.entries.every(
      (entry) =>
          after.containsKey(entry.key) && after[entry.key] == entry.value,
    );

/// Requires both provisioning and lifecycle evidence before any removal.
///
/// [created] and [current] must identify the same runtime. The child
/// observed [owned_lock] after [lock_absent_at_launch], and [current_lock]
/// must still match it. [endpoint_absent] confirms endpoint disposal.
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
