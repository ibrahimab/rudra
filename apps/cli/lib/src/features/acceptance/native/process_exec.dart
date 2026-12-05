import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// Replaces this development-only macOS helper with one owned subprocess.
///
/// [arguments] contains the umask policy, an absolute executable path, and
/// its arguments. For example, the supervisor can pass
/// [`'private-umask'`, `'/usr/bin/umask'`] to inspect the host policy.
///
/// Darwin's `setpgid` gives the runner a process group for signalling build
/// hooks and compiler children on timeout. `execv` preserves the child PID
/// for exit collection, native file inspection and foreground host shutdown.
/// `umask` affects only the child before replacement and allows SQLite's
/// shared recovery files to keep group access.
///
/// Success replaces the process and never returns. Invalid arguments exit
/// with status 64, and an unsupported platform or a native failure exits 70.
Never main(List<String> arguments) {
  if (!Platform.isMacOS) {
    stderr.writeln('Acceptance process supervision requires macOS.');
    exit(70);
  }
  if (arguments.length < 2 ||
      !['private-umask', 'inherit-umask'].contains(arguments.first) ||
      !arguments[1].startsWith('/') ||
      arguments.any((argument) => argument.contains('\u0000'))) {
    stderr.writeln(
      'Expected a process umask policy and an absolute executable path.',
    );
    exit(64);
  }
  final native = DynamicLibrary.process();
  // Zero selects the calling process for both the PID and its new group ID.
  final set_group = native
      .lookupFunction<Int Function(Int, Int), int Function(int, int)>(
        'setpgid',
      );
  if (set_group(0, 0) != 0) {
    stderr.writeln('Unable to establish an acceptance process group.');
    exit(70);
  }

  if (arguments.first == 'private-umask') {
    // Darwin mode_t is 16 bits. POSIX 0007 masks access for other users.
    final umask = native
        .lookupFunction<Uint16 Function(Uint16), int Function(int)>('umask');
    umask(0x007);
  }

  using((arena) {
    // The arena zero-initializes the final pointer required by execv.
    final argv = arena<Pointer<Utf8>>(arguments.length);
    for (var i = 1; i < arguments.length; i++) {
      argv[i - 1] = arguments[i].toNativeUtf8(allocator: arena);
    }
    final exec = native
        .lookupFunction<
          Int Function(Pointer<Utf8>, Pointer<Pointer<Utf8>>),
          int Function(Pointer<Utf8>, Pointer<Pointer<Utf8>>)
        >('execv');
    exec(argv[0], argv);
  });
  stderr.writeln('Unable to execute ${arguments[1]}.');
  exit(70);
}
