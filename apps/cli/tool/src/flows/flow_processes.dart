import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'flow_report.dart';

/// Explicit subprocess arguments and execution requirements.
final class FlowInvocation {
  const FlowInvocation(
    this.executable,
    this.arguments, {
    this.timeout = const Duration(seconds: 20),
    this.separate_group = false,
    this.private_umask = false,
    this.clean_environment = true,
  });

  final String executable;
  final List<String> arguments;
  final Duration timeout;
  final bool separate_group;
  final bool private_umask;
  final bool clean_environment;
}

/// Starts a managed child and attaches its diagnostics to the given stage.
typedef StartFlowChild = Future<FlowChild> Function(
  FlowInvocation invocation,
  FlowStage stage,
  int? expected,
);

/// A child owned by this acceptance run.
abstract interface class FlowChild {
  int get pid;
  bool get exited;
  Future<ProcessResult> wait(Duration timeout);
  Future<({ProcessResult result, bool forced})> stop();
}

/// Supervises subprocesses with bounded output, waits and termination.
final class FlowProcesses {
  FlowProcesses(this.repo_root);
  final Directory repo_root;
  final _active = <_Child>{};
  bool _interrupted = false;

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
                '${repo_root.path}/apps/cli/tool/src/flows/process_exec.dart',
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

final class _Child implements FlowChild {
  _Child(
    this._process,
    this._group,
    this._evidence, {
    required bool relay_signals,
  }) : _relay_signals = relay_signals {
    _out = _Output(_process.stdout);
    _err = _Output(_process.stderr);
    _process.stdin.close().ignore();
    _exit = _process.exitCode.then((code) {
      _evidence['observed_exit_status'] = code;
      return _status = code;
    });
    done = _finished();
    done.ignore();
  }

  final Process _process;
  final bool _group;
  final bool _relay_signals;
  final Map<String, Object?> _evidence;
  late final _Output _out;
  late final _Output _err;
  late final Future<int> _exit;
  late final Future<ProcessResult> done;
  Future<({ProcessResult result, bool forced})>? _stopping;
  int? _status;
  bool _finished_capturing = false;

  @override
  int get pid => _process.pid;

  @override
  bool get exited => _status != null;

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

  @override
  Future<ProcessResult> wait(Duration timeout) => done.timeout(timeout);

  @override
  Future<({ProcessResult result, bool forced})> stop() => _stopping ??= _stop();

  void _signal(ProcessSignal signal, {required bool group}) {
    if (_finished_capturing && exited) return;
    if (group && _group && Process.killPid(-pid, signal)) return;
    if (!exited) _process.kill(signal);
  }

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

final class _Output {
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

  static const _limit = 128 * 1024;
  final _buffer = StringBuffer();
  final _done = Completer<void>();
  late final StreamSubscription<String> _subscription;
  bool _truncated = false;

  String get text => '$_buffer${_truncated ? '\n[output truncated]' : ''}';
  Future<void> get done => _done.future;

  Future<void> cancel() async {
    await _subscription.cancel();
    if (!_done.isCompleted) _done.complete();
  }
}
