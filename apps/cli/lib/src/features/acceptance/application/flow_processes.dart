import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'flow_report.dart';

/// Explicit subprocess arguments and execution requirements.
///
/// An acceptance stage can run the exact compiled CLI with argument vector
/// [host, verify]. An argument containing spaces remains a single process
/// argument.
///
/// Each argument remains one argv entry, including a path with spaces.
///
/// Example:
/// ```dart
/// const invocation = FlowInvocation(
///   '/usr/bin/stat',
///   ['-f', '%N', '/private/tmp/Acceptance Bundle'],
///   timeout: Duration(seconds: 5),
/// );
/// ```
final class FlowInvocation {
  /// Defines one executable and its exact argument vector.
  ///
  /// [executable] is an absolute path and [arguments] supplies argv entries.
  /// [timeout] bounds a short command wait. [separate_group] lets the macOS
  /// supervisor signal descendants. [private_umask] also starts the helper
  /// and applies the host policy. [clean_environment] omits inherited variables.
  const FlowInvocation(
    this.executable,
    this.arguments, {
    this.timeout = const Duration(seconds: 20),
    this.separate_group = false,
    this.private_umask = false,
    this.clean_environment = true,
    this.standard_input,
  });

  /// Absolute executable path used without a shell.
  final String executable;

  /// Arguments passed in this order without shell expansion.
  final List<String> arguments;

  /// Time allowed for completion and diagnostic capture.
  final Duration timeout;

  /// Whether to create a macOS process group for this child.
  final bool separate_group;

  /// Whether to apply POSIX 0007 before executing the child.
  final bool private_umask;

  /// Whether to pass only the supervisor’s fixed environment.
  final bool clean_environment;

  /// Optional input closed after delivery to the child.
  final String? standard_input;
}

/// Starts a managed child and attaches its diagnostics to the given stage.
/// [invocation] describes the child. [stage] owns its diagnostics.
/// [expected] is the expected exit code, or null if the caller interprets it.
/// A spawn failure propagates after the supervisor records it.
///
/// The foreground-host acceptance stage supplies an invocation and its own
/// [FlowStage] so the launcher can attach the supervised child's diagnostics to
/// that stage.
typedef StartFlowChild = Future<FlowChild> Function(
  FlowInvocation invocation,
  FlowStage stage,
  int? expected,
);

/// A child owned by this acceptance run.
///
/// After a supervised host becomes ready, use its exit future to distinguish
/// process exit from a wait deadline. On cleanup call stop and record whether
/// it forced termination.
///
/// `child` is the foreground process returned by FlowProcesses.start. Check
/// whether cleanup needed to force termination.
///
/// Example:
/// ```dart
/// final termination = await child.stop(); // returns: ({bool forced, ProcessResult result})
/// final stopped_gracefully = !termination.forced;
/// ```
abstract interface class FlowChild {
  /// PID of the child, kept across any exec replacement.
  int get pid;

  /// Whether the operating system has reported the child exit.
  bool get exited;

  /// Returns exit status and captured streams within [timeout].
  /// A timeout leaves termination to the caller.
  Future<ProcessResult> wait(Duration timeout);

  /// Requests graceful termination, then forces termination if needed.
  /// Returns whether force was needed, or throws when disposal is unconfirmed.
  Future<({ProcessResult result, bool forced})> stop();
}

/// Supervises subprocesses with bounded output, waits and termination.
///
/// A stage submits its invocation and deadline. Supervision captures bounded
/// stdout and stderr separately, so a verbose child cannot cause unbounded
/// diagnostic retention.
///
/// Run from the checkout. The stage records the child invocation and its exit
/// status.
///
/// Example:
/// ```dart
/// final processes = FlowProcesses(Directory.current);
/// final stage = FlowStage('echo');
/// final child = await processes.start(
///   const FlowInvocation('/bin/echo', ['ready']),
///   stage,
///   0,
/// ); // returns: FlowChild
/// try {
///   final result = await child.wait(const Duration(seconds: 5)); // returns: ProcessResult
///   assert(result.stdout.toString().trim() == 'ready');
/// } finally {
///   if (!child.exited) await child.stop();
/// }
/// ```
final class FlowProcesses {
  /// Creates an idle supervisor for children running from [repo_root].
  FlowProcesses(this.repo_root);

  /// Checkout path used for working directories and the Dart exec helper.
  final Directory repo_root;

  /// Children whose exit or stream capture remains outstanding.
  final _active = <_Child>{};

  /// Whether a signal has closed admission to new children.
  bool _interrupted = false;

  /// Starts [invocation] and attaches diagnostics to [stage].
  ///
  /// [expected] supplies the exit status recorded for comparison.
  /// The grouped form uses the macOS helper in this checkout. A spawn failure
  /// is recorded before propagation. An interrupt closes admission.
  Future<FlowChild> start(
    FlowInvocation invocation,
    FlowStage stage,
    int? expected,
  ) async {
    final evidence = <String, Object?>{
      'executable': invocation.executable,
      'arguments': invocation.arguments,
      'expected_exit_status': expected,
      'observed_exit_status': null,
    };
    stage.processes.add(evidence);
    try {
      if (_interrupted) throw StateError('Acceptance was interrupted.');
      final group = invocation.separate_group || invocation.private_umask;
      final process = await Process.start(
        group ? Platform.resolvedExecutable : invocation.executable,
        group
            ? [
                '${repo_root.path}/apps/cli/lib/src/features/acceptance/native/process_exec.dart',
                invocation.private_umask ? 'private-umask' : 'inherit-umask',
                invocation.executable,
                ...invocation.arguments,
              ]
            : invocation.arguments,
        workingDirectory: repo_root.path,
        includeParentEnvironment: !invocation.clean_environment,
        environment: {
          'LC_ALL': 'C',
          if (invocation.clean_environment)
            'PATH': '/usr/bin:/bin:/usr/sbin:/sbin',
        },
      );
      final child = _Child(
        process,
        group,
        evidence,
        relay_signals: invocation.executable == '/usr/bin/sudo',
        standard_input: invocation.standard_input,
      );
      _active.add(child);
      child.done.whenComplete(() => _active.remove(child)).ignore();
      if (_interrupted) await child.stop();
      return child;
    } catch (error) {
      evidence['error'] = error.toString();
      rethrow;
    }
  }

  /// Stops only subprocesses launched by this supervisor.
  Future<void> interrupt() async {
    _interrupted = true;
    await Future.wait(_active.toList().map((child) => child.stop()));
  }
}

/// Collects a short command's result and cleans up on timeout or I/O failure.
///
/// [start] launches [invocation] and attaches diagnostics to [stage].
/// [expected] is recorded for the caller’s assertion. Returns the observed
/// result even if its status differs. Wait and disposal failures propagate.
Future<ProcessResult> run_flow_process(
  StartFlowChild start,
  FlowInvocation invocation,
  FlowStage stage, {
  int? expected = 0,
}) async {
  final child = await start(invocation, stage, expected);
  try {
    return await child.wait(invocation.timeout);
  } catch (_) {
    final stopped = await child.stop();
    stage.processes.last['termination'] = stopped.forced
        ? 'forced'
        : 'terminated';
    rethrow;
  }
}

/// Owns a Process and the two capture streams until disposal.
final class _Child implements FlowChild {
  /// Begins capture for [_process] and records results into [_evidence].
  /// [_group] permits group signalling. [relay_signals] sends SIGTERM to
  /// sudo itself so it can relay the signal to the privileged child.
  _Child(
    this._process,
    this._group,
    this._evidence, {
    required bool relay_signals,
    required String? standard_input,
  }) : _relay_signals = relay_signals {
    _out = _Output(_process.stdout);
    _err = _Output(_process.stderr);
    if (standard_input != null) _process.stdin.write(standard_input);
    _process.stdin.close().ignore();
    _exit = _process.exitCode.then((code) {
      _evidence['observed_exit_status'] = code;
      return _status = code;
    });
    done = _finished();
    done.ignore();
  }

  /// Managed operating-system process.
  final Process _process;

  /// Whether this child was launched with a private process group.
  final bool _group;

  /// Whether the initial SIGTERM must be relayed by sudo.
  final bool _relay_signals;

  /// Stage-owned report entry updated as capture and exit complete.
  final Map<String, Object?> _evidence;

  /// Bounded standard output capture.
  late final _Output _out;

  /// Bounded standard error capture.
  late final _Output _err;

  /// Exit notification independent of pipe closure.
  late final Future<int> _exit;

  /// Combined exit and stream completion observed by the supervisor.
  late final Future<ProcessResult> done;

  /// Shared termination request so cleanup and interruption cannot race.
  Future<({ProcessResult result, bool forced})>? _stopping;

  /// Observed exit status, populated when the OS reports it.
  int? _status;

  /// Whether capture has released its ownership of the child pipes.
  bool _finished_capturing = false;

  /// PID used for native file observation and group signalling.
  @override
  int get pid => _process.pid;

  /// Whether an exit code has been received, even while draining output.
  @override
  bool get exited => _status != null;

  /// Awaits OS exit and both streams, then records diagnostics even on error.
  Future<ProcessResult> _finished() async {
    try {
      final status = await _exit;
      await Future.wait([_out.done, _err.done]);
      return ProcessResult(pid, status, _out.text, _err.text);
    } finally {
      _evidence['stdout'] = _out.text;
      _evidence['stderr'] = _err.text;
      _finished_capturing = true;
    }
  }

  /// Applies the caller’s deadline to both exit and diagnostic capture.
  @override
  Future<ProcessResult> wait(Duration timeout) => done.timeout(timeout);

  /// Reuses the same termination future across concurrent cleanup callers.
  @override
  Future<({ProcessResult result, bool forced})> stop() => _stopping ??= _stop();

  /// Sends [signal] only to the owned child or its private [group].
  /// A direct signal covers a helper stopped before setpgid.
  void _signal(ProcessSignal signal, {required bool group}) {
    if (_finished_capturing && exited) return;
    if (group && _group && Process.killPid(-pid, signal)) return;
    if (!exited) _process.kill(signal);
  }

  /// Requests SIGTERM, escalates to SIGKILL after five seconds, and bounds
  /// pipe disposal. Throws [StateError] when the child exit remains unconfirmed.
  Future<({ProcessResult result, bool forced})> _stop() async {
    _signal(ProcessSignal.sigterm, group: !_relay_signals);
    try {
      return (result: await wait(const Duration(seconds: 5)), forced: false);
    } on TimeoutException {
      _signal(ProcessSignal.sigkill, group: true);
      try {
        return (result: await wait(const Duration(seconds: 2)), forced: true);
      } on TimeoutException {
        // An inherited pipe must never leave the development runner hanging.
        await Future.wait([_out.cancel(), _err.cancel()])
            .timeout(const Duration(seconds: 2));
        throw StateError('Unable to confirm termination of child $pid.');
      }
    }
  }
}

/// Drains one child pipe while retaining a bounded diagnostic prefix.
final class _Output {
  /// Begins decoding [bytes] immediately to avoid a full pipe blocking the child.
  _Output(Stream<List<int>> bytes) {
    _subscription = bytes
        .transform(const Utf8Decoder(allowMalformed: true))
        .listen(
          (chunk) {
            final remaining = _limit - _buffer.length;
            if (remaining > 0) {
              _buffer.write(
                chunk.length <= remaining
                    ? chunk
                    : chunk.substring(0, remaining),
              );
            }
            if (chunk.length > remaining) _truncated = true;
          },
          onDone: _done.complete,
          onError: _done.completeError,
          cancelOnError: true,
        );
  }

  /// Maximum retained characters per pipe. Remaining data is still drained.
  static const _limit = 128 * 1024;

  /// Retained diagnostic prefix.
  final _buffer = StringBuffer();

  /// Completion or capture error for the decoder stream.
  final _done = Completer<void>();

  /// The decoder subscription cancelled during forced cleanup.
  late final StreamSubscription<String> _subscription;

  /// Whether the stream exceeded the retained diagnostic limit.
  bool _truncated = false;

  /// Returns the prefix and a truncation marker when applicable.
  String get text => '$_buffer${_truncated ? '\n[output truncated]' : ''}';

  /// Completes after the pipe closes, or fails if capture fails.
  Future<void> get done => _done.future;

  /// Stops draining the pipe and completes outstanding capture waiters.
  Future<void> cancel() async {
    await _subscription.cancel();
    if (!_done.isCompleted) _done.complete();
  }
}
