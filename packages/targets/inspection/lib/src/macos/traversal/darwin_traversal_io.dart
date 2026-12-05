import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';

import '../darwin_directory_reader.dart';
import 'darwin_traversal_resource.dart';

/// Native C ABI for directory descriptor opening.
///
/// No creation flag or variadic mode argument is supplied.
typedef _OpenAtNative = Int32 Function(Int32, Pointer<Utf8>, Int32);

/// Dart representation of descriptor-relative opening.
typedef _OpenAtDart = int Function(int, Pointer<Utf8>, int);

/// Native C ABI for descriptor closure.
typedef _CloseNative = Int32 Function(Int32);

/// Dart representation of descriptor closure.
typedef _CloseDart = int Function(int);

/// Native C ABI for observing thread-local errno.
typedef _ErrnoNative = Pointer<Int32> Function();

/// Dart representation of the errno accessor.
typedef _ErrnoDart = Pointer<Int32> Function();

/// Supplies read-only native directory resource acquisition.
///
/// All descendant acquisition is relative to an established
/// directory descriptor and protects the final component
/// against symbolic-link traversal.
///
/// Example:
/// ```dart
/// import 'package:rudra_target_inspection/src/macos/traversal/darwin_traversal_io.dart';
///
/// void main() {
///   final native = DarwinTraversalIo(); // returns: DarwinTraversalIo
///   final root = native.open_root(); // returns: DarwinTraversalResource
///
///   try {
///     print(root.descriptor); // prints: the acquired native descriptor number
///   } finally {
///     root.close();
///   }
/// }
/// ```
final class DarwinTraversalIo {
  /// Creates native traversal I/O bindings.
  ///
  /// Throws [UnsupportedError] outside macOS.
  /// Construction does not open filesystem resources.
  DarwinTraversalIo() {
    if (!Platform.isMacOS) {
      throw UnsupportedError('Darwin traversal requires macOS.');
    }
  }

  /// Darwin AT_FDCWD.
  static const _at_current_directory = -2;

  /// Darwin O_RDONLY.
  static const _open_read_only = 0x00000000;

  /// Darwin O_NOFOLLOW.
  static const _open_no_follow = 0x00000100;

  /// Darwin O_DIRECTORY.
  static const _open_directory_only = 0x00100000;

  /// Darwin O_CLOEXEC.
  static const _open_close_on_exec = 0x01000000;

  /// Mandatory read-only directory acquisition flags.
  static const _directory_flags =
      _open_read_only |
      _open_no_follow |
      _open_directory_only |
      _open_close_on_exec;

  /// Strict lexical validation for immediate components.
  static const _semantics = PosixTargetPathSemantics();

  /// Native process symbol library.
  late final DynamicLibrary _library = DynamicLibrary.process();

  /// Bound native descriptor-relative opening function.
  late final _OpenAtDart _open_at = _library
      .lookupFunction<_OpenAtNative, _OpenAtDart>('openat');

  /// Bound native descriptor release function.
  late final _CloseDart _close = _library
      .lookupFunction<_CloseNative, _CloseDart>('close');

  /// Bound native errno accessor.
  late final _ErrnoDart _errno = _library
      .lookupFunction<_ErrnoNative, _ErrnoDart>('__error');

  /// Lazily initialized directory enumeration capability.
  late final DarwinDirectoryReader _reader = DarwinDirectoryReader();

  /// Opens the native filesystem namespace root.
  ///
  /// Returns an independently owned directory resource.
  /// Native opening failures propagate.
  DarwinTraversalResource open_root() {
    return _open(_at_current_directory, '/', '/');
  }

  /// Opens one immediate child directory of [parent].
  ///
  /// [name] must identify exactly one immediate component.
  /// [path] supplies diagnostic context only.
  ///
  /// Returns an independently owned directory resource.
  /// Native failures preserve their original errno.
  DarwinTraversalResource open_child(
    DarwinTraversalResource parent,
    String name, {
    required String path,
  }) {
    _semantics.validate_component(name);

    return _open(parent.descriptor, name, path);
  }

  /// Opens [name] relative to [descriptor].
  ///
  /// [path] identifies the attempted operation in diagnostics.
  ///
  /// Transfers successful native acquisition into a dedicated
  /// resource owner.
  DarwinTraversalResource _open(int descriptor, String name, String path) {
    final native_name = name.toNativeUtf8(allocator: calloc);

    try {
      final opened = _open_at(descriptor, native_name, _directory_flags);

      if (opened < 0) {
        throw _failure('openat', path);
      }

      return DarwinTraversalResource(
        descriptor: opened,
        path: path,
        create_reader: () => _reader,
        close_descriptor: _release,
      );
    } finally {
      calloc.free(native_name);
    }
  }

  /// Releases [descriptor] without retrying an ambiguous native close.
  void _release(int descriptor, String path) {
    if (_close(descriptor) != 0) {
      throw _failure('close', path);
    }
  }

  /// Captures the native error immediately after [operation] fails.
  FileSystemException _failure(String operation, String path) {
    final error_number = _errno().value;

    return FileSystemException(
      'Native $operation failed.',
      path,
      OSError(operation, error_number),
    );
  }
}
