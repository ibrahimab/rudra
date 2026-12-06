import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// Observes the exit of one process through Darwin's EVFILT_PROC.
///
/// The managed host shutdown path can watch the verified PID through native
/// process-exit observation while waiting for graceful termination.
///
/// `pid` is the process ID of the foreground host owned by the caller.
///
/// Example:
/// ```dart
/// final watcher = DarwinProcessExit.watch(pid);
/// try {
///   await watcher.wait(const Duration(seconds: 5));
/// } finally {
///   watcher.close();
/// }
/// ```
final class DarwinProcessExit {
  DarwinProcessExit._(this._queue);

  final int _queue;

  /// Subscribes before the caller sends a shutdown request.
  ///
  /// The kernel associates the event with the observed process, so a later
  /// process reusing the numeric PID cannot satisfy the wait.
  factory DarwinProcessExit.watch(int pid) {
    final queue = _kqueue();
    if (queue < 0) _fail('create a process exit queue');
    final event = calloc<_Kevent64>();
    try {
      event.ref
        ..ident = pid
        ..filter = _process_filter
        ..flags = _add
        ..fflags = _note_exit | _note_exit_status;
      if (_kevent(queue, event, 1, nullptr, 0, 0, nullptr) < 0) {
        _fail('observe process $pid');
      }
      return DarwinProcessExit._(queue);
    } catch (_) {
      _close(queue);
      rethrow;
    } finally {
      calloc.free(event);
    }
  }

  /// Waits at most [timeout] for the kernel to confirm successful exit.
  Future<void> wait(Duration timeout) async {
    final clock = Stopwatch()..start();
    final event = calloc<_Kevent64>();
    try {
      do {
        final count = _kevent(
          _queue,
          nullptr,
          0,
          event,
          1,
          _immediate,
          nullptr,
        );
        if (count < 0 && _errno().value != _interrupted) {
          _fail('read the process exit event');
        }
        if (count == 1) {
          const expected = _note_exit | _note_exit_status;
          if (event.ref.fflags & expected != expected) {
            throw StateError(
              'Rudra host exit status could not be established.',
            );
          }
          if (event.ref.data != 0) {
            throw StateError(
              'Rudra host exited unsuccessfully (wait status ${event.ref.data}).',
            );
          }
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      } while (clock.elapsed < timeout);
      throw StateError(
        'Rudra host process termination could not be confirmed.',
      );
    } finally {
      calloc.free(event);
    }
  }

  /// Releases the native observation descriptor.
  void close() {
    if (_close(_queue) < 0) _fail('close the process exit queue');
  }
}

const _process_filter = -5; // EVFILT_PROC
const _add = 1; // EV_ADD
const _note_exit = 0x80000000; // NOTE_EXIT
const _note_exit_status = 0x04000000; // NOTE_EXITSTATUS
const _immediate = 1; // KEVENT_FLAG_IMMEDIATE
const _interrupted = 4; // EINTR

void _fail(String operation) {
  final errno = _errno().value;
  throw OSError('Could not $operation.', errno);
}

final class _Kevent64 extends Struct {
  @Uint64()
  external int ident;
  @Int16()
  external int filter;
  @Uint16()
  external int flags;
  @Uint32()
  external int fflags;
  @Int64()
  external int data;
  @Uint64()
  external int udata;
  @Array(2)
  external Array<Uint64> ext;
}

final _native = DynamicLibrary.process();
final _kqueue = _native.lookupFunction<Int32 Function(), int Function()>(
  'kqueue',
);
final _close = _native.lookupFunction<Int32 Function(Int32), int Function(int)>(
  'close',
);
final _errno = _native
    .lookupFunction<Pointer<Int32> Function(), Pointer<Int32> Function()>(
      '__error',
    );
final _kevent = _native
    .lookupFunction<
      Int32 Function(
        Int32,
        Pointer<_Kevent64>,
        Int32,
        Pointer<_Kevent64>,
        Int32,
        Uint32,
        Pointer<Void>,
      ),
      int Function(
        int,
        Pointer<_Kevent64>,
        int,
        Pointer<_Kevent64>,
        int,
        int,
        Pointer<Void>,
      )
    >('kevent64');
