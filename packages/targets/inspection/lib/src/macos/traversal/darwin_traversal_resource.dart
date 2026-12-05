import '../darwin_directory_reader.dart';

/// Owns one established native directory descriptor.
///
/// Enumeration is initialized lazily. Ownership transfers
/// internally to a native directory cursor when required.
///
/// A partially selected ancestor can therefore be used for
/// descriptor-relative access without beginning enumeration.
///
/// Supply the native traversal binding resolved for the current macOS process.
///
/// ```dart
/// import 'package:rudra_target_inspection/src/macos/traversal/darwin_traversal_io.dart';
///
/// void own_resource(DarwinTraversalIo native) {
///   final resource = native.open_root(); // returns: DarwinTraversalResource
///
///   try {
///     print(resource.descriptor); // prints: the acquired native descriptor number
///   } finally {
///     resource.close();
///   }
/// }
/// ```
final class DarwinTraversalResource {
  /// Creates an owner for an already opened descriptor.
  ///
  /// [descriptor] transfers native descriptor ownership.
  /// [path] supplies diagnostic context.
  /// [create_reader] supplies lazy directory enumeration.
  /// [close_descriptor] supplies native descriptor release.
  ///
  /// Construction does not begin enumeration.
  DarwinTraversalResource({
    required int descriptor,
    required this.path,
    required DarwinDirectoryReader Function() create_reader,
    required void Function(int, String) close_descriptor,
  }) : _descriptor = descriptor,
       _create_reader = create_reader,
       _close_descriptor = close_descriptor;

  /// Diagnostic native directory location.
  final String path;

  /// Owned native descriptor.
  final int _descriptor;

  /// Lazy directory enumeration capability.
  final DarwinDirectoryReader Function() _create_reader;

  /// Native descriptor release operation.
  final void Function(int, String) _close_descriptor;

  /// Enumeration cursor owning the descriptor after adoption.
  DarwinDirectoryCursor? _cursor;

  /// Whether native release has already been attempted.
  bool _release_attempted = false;

  /// Previously observed release failure, when applicable.
  Object? _release_failure;

  /// Stack trace associated with a previous release failure.
  StackTrace? _release_stack;

  /// Returns the active native descriptor.
  ///
  /// Throws [StateError] after resource release was attempted.
  int get descriptor {
    if (_release_attempted) {
      throw StateError('Directory resource is no longer active.');
    }

    return _descriptor;
  }

  /// Returns the next immediate directory entry name.
  ///
  /// Initializes native enumeration on the first invocation.
  ///
  /// Returns null only after successful end-of-directory.
  /// Native enumeration failures propagate.
  String? next_name() {
    final active_descriptor = descriptor;

    final cursor = _cursor ??= _create_reader().adopt_descriptor(
      active_descriptor,
      path: path,
    );

    return cursor.next_name();
  }

  /// Releases the owned native resource.
  ///
  /// Repeated successful release is harmless.
  ///
  /// Failed release is retained and propagated. Native close
  /// must not be blindly retried because the descriptor number
  /// may already have been released and reused.
  void close() {
    if (_release_attempted) {
      _rethrow_release_failure();
      return;
    }

    _release_attempted = true;

    try {
      final cursor = _cursor;

      if (cursor != null) {
        cursor.close();
      } else {
        _close_descriptor(_descriptor, path);
      }
    } catch (error, stack) {
      _release_failure = error;
      _release_stack = stack;
      rethrow;
    }
  }

  /// Preserves an earlier unconfirmed resource release outcome.
  void _rethrow_release_failure() {
    final failure = _release_failure;

    if (failure != null) {
      Error.throwWithStackTrace(failure, _release_stack!);
    }
  }
}
