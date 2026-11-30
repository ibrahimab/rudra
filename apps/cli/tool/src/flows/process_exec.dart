import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

// Each wrapped child gets a private process group so timed-out builds can
// be stopped together with compiler and build-hook subprocesses. execv
// preserves the PID, including for the foreground production host.
Never main(List<String> arguments) {
  final native = DynamicLibrary.process();
  final set_group = native
      .lookupFunction<Int Function(Int, Int), int Function(int, int)>(
        'setpgid',
      );
  if (set_group(0, 0) != 0) {
    stderr.writeln('Unable to establish an acceptance process group.');
    exit(70);
  }

  if (arguments.first == 'private-umask') {
    final umask = native
        .lookupFunction<Uint16 Function(Uint16), int Function(int)>('umask');
    umask(0x007);
  }

  using((arena) {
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
