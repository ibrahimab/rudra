import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';

import 'darwin_directory_reader.dart';
import 'darwin_readlink.dart';
import 'mac_os_inspection_mapper.dart';

const int _errno_invalid_argument = 22;
const int _errno_symbolic_link_loop = 62;

/// Performs read-only filesystem inspection on macOS.
///
/// Uses Darwin's native `lstat` operation to examine filesystem
/// entries without following symbolic links in their final path
/// component.
///
/// Provides [capabilities_for], [inspect], [list_directory],
/// and [read_symbolic_link] using native macOS operations.
///
/// The implementation remains read-only and does not perform
/// recursive aggregation or make cleanup decisions.
///
/// Implements [TargetInspector], allowing the platform-independent
/// SDK to consume macOS filesystem observations without depending
/// on the concrete adapter.
///
/// All four contract operations are implemented. Their behavior
/// is verified by native and contract-level integration tests.
///
/// No filesystem modifications are performed.
///
/// Important limitations:
/// - Requires a 64-bit macOS Dart runtime.
/// - Intermediate symbolic links may still be followed.
/// - Inspection does not establish session-root containment.
/// - Observations are not atomic filesystem snapshots.
/// - Native `lstat` is synchronous and may block the calling isolate.
/// - No metadata observation authorizes cleanup or deletion.
///
/// Example:
/// ```dart
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
/// import 'package:rudra_target_inspection/rudra_target_inspection.dart';
///
/// Future<void> main() async {
///   final inspector = MacOsTargetInspector(); // returns: MacOsTargetInspector
///
///   final entry = await inspector.inspect(TargetPath('/tmp/example.txt'));
///   // returns: FilesystemEntry
///
///   print(entry.kind); // prints: the inspected entry’s kind
/// }
/// ```
final class MacOsTargetInspector implements TargetInspector {
  /// Creates a macOS filesystem inspector.
  ///
  /// Initializes the private Darwin native inspection bridge.
  ///
  /// Throws [UnsupportedError] when constructed outside macOS.
  ///
  /// Native symbol resolution failures are propagated rather than
  /// interpreted as missing filesystem capabilities.
  ///
  /// Construction does not inspect or modify filesystem content.
  MacOsTargetInspector() : _native = DarwinLStat();

  /// Native lstat reader used for the terminal path component.
  final DarwinLStat _native;

  // Lazily initialize directory bindings only when enumeration
  // is first requested. Existing inspect() behavior is unchanged.
  /// Native directory reader initialized on first use.
  late final DarwinDirectoryReader _directory_reader = DarwinDirectoryReader();

  // Resolve native readlink bindings only when a symbolic-link
  // destination is requested. Inspection and enumeration do not
  // depend on this additional native reader.
  /// Native symbolic-link reader initialized on first use.
  late final DarwinReadLink _symbolic_link_reader = DarwinReadLink();

  /// Inspects one filesystem entry without following its final link.
  ///
  /// [path] must contain an absolute macOS/POSIX path.
  ///
  /// Paths ending in `/`, other than the root path itself, are
  /// rejected by the current native bridge. This prevents a
  /// trailing separator from changing final-link resolution.
  ///
  /// The original path spelling is preserved in the result.
  /// No canonicalization or home-directory expansion occurs.
  ///
  /// Returns a [FilesystemEntry] describing the observed type
  /// and currently supported metadata.
  ///
  /// Logical size is the native `st_size` value for the individual
  /// entry, not a recursive directory size. A negative value is
  /// represented as null rather than fabricated as zero.
  ///
  /// Allocated size is derived from native 512-byte block counts.
  /// It does not represent exclusively owned or recoverable storage.
  ///
  /// Filesystem identity combines the native device and inode
  /// identifiers. It is meaningful only within the same live
  /// macOS target identity namespace. Identity reuse is possible.
  ///
  /// POSIX permission bits are reported without inferring effective
  /// access. Effective access fields remain null.
  ///
  /// Modification and access timestamps are converted from native
  /// Darwin timespec values into UTC DateTime observations.
  ///
  /// Native nanosecond precision is reduced to microseconds.
  /// Invalid or unrepresentable timestamps remain null.
  ///
  /// Access timestamps may be stale when filesystem access-time
  /// updates are disabled or deferred.
  ///
  /// Creation time remains null because native birthtime may
  /// silently fall back to inode status-change time on filesystems
  /// that do not support true creation timestamps.
  ///
  /// Completes with [TargetInspectionException] when inspection
  /// fails. The operation is always
  /// [TargetInspectionOperation.inspect].
  ///
  /// Recognized native failures are mapped to specific error codes.
  /// Unclassified native failures become
  /// [TargetInspectionErrorCode.ioFailure].
  ///
  /// The original native exception is preserved as the cause.
  ///
  /// Discovers supported inspection capabilities at a macOS path.
  ///
  /// [path] must identify an addressable filesystem entry using
  /// an absolute macOS path. The final symbolic-link component
  /// is inspected as a link rather than followed.
  ///
  /// This operation validates the requested location through
  /// native lstat() before reporting the adapter's capabilities.
  /// It does not recursively inspect directories or their children.
  ///
  /// The returned [TargetCapabilities] is an immutable snapshot
  /// of features the adapter can provide where applicable.
  ///
  /// A supported status does not guarantee that a particular
  /// filesystem entry has a valid value for that feature.
  /// Filesystem-specific behavior and unavailable observations
  /// may still cause individual metadata fields to be null.
  ///
  /// Creation-time support remains unknown because the native
  /// birthtime field does not reliably distinguish actual
  /// creation time from filesystem-dependent fallback values.
  ///
  /// Effective-access inspection is unsupported by this adapter.
  /// POSIX permission bits are not used to infer effective access.
  ///
  /// Capability observations are not authorization guarantees.
  /// They may become stale if a filesystem is remounted,
  /// replaced, or otherwise changed.
  ///
  /// Throws [TargetInspectionException] when the requested
  /// location cannot be inspected.
  ///
  /// Errors use [TargetInspectionOperation.capabilitiesFor],
  /// retain the original [TargetPath], and preserve the native
  /// failure as their diagnostic cause.
  ///
  /// No filesystem content is modified.
  ///
  /// Example:
  /// ```dart
  /// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
  /// import 'package:rudra_target_inspection/rudra_target_inspection.dart';
  ///
  /// Future<void> main() async {
  ///   final inspector = MacOsTargetInspector(); // returns: MacOsTargetInspector
  ///
  ///   final capabilities = await inspector.capabilities_for(TargetPath('/tmp'));
  ///   // returns: TargetCapabilities
  ///
  ///   final status = capabilities.status_for(TargetInspectionFeature.allocatedSize);
  ///   // returns: TargetCapabilityStatus
  ///
  ///   print(status); // prints: the path-specific capability status for allocated size
  ///   // TargetCapabilityStatus.supported
  /// }
  /// ```
  @override
  Future<TargetCapabilities> capabilities_for(TargetPath path) async {
    try {
      // Confirm that the requested entry is addressable.
      // lstat does not follow the final symbolic link.
      //
      // A missing or inaccessible entry must produce a typed
      // failure, never a seemingly successful capabilities map.
      _native.inspect(path.value);
    } on ArgumentError catch (error) {
      throw TargetInspectionException(
        code: TargetInspectionErrorCode.invalidPath,
        operation: TargetInspectionOperation.capabilitiesFor,
        path: path,
        message: 'Invalid absolute macOS capability path.',
        cause: error,
      );
    } on FileSystemException catch (error) {
      throw TargetInspectionException(
        code: _translate_errno(error.osError?.errorCode),
        operation: TargetInspectionOperation.capabilitiesFor,
        path: path,
        message: 'macOS could not inspect the capability location.',
        cause: error,
      );
    }

    // These statuses describe features implemented by this
    // adapter, not guaranteed availability of metadata for
    // every entry or every mounted filesystem.
    //
    // No unsupported or unknown feature is promoted to
    // supported based on assumptions about APFS or macOS.
    return TargetCapabilities(
      statuses: const {
        TargetInspectionFeature.logicalFileSize:
            TargetCapabilityStatus.supported,
        TargetInspectionFeature.allocatedSize: TargetCapabilityStatus.supported,
        TargetInspectionFeature.creationTime: TargetCapabilityStatus.unknown,
        TargetInspectionFeature.modificationTime:
            TargetCapabilityStatus.supported,
        TargetInspectionFeature.accessTime: TargetCapabilityStatus.supported,
        TargetInspectionFeature.filesystemIdentity:
            TargetCapabilityStatus.supported,
        TargetInspectionFeature.posixMode: TargetCapabilityStatus.supported,
        TargetInspectionFeature.effectiveAccess:
            TargetCapabilityStatus.unsupported,
        TargetInspectionFeature.symbolicLinkTarget:
            TargetCapabilityStatus.supported,
      },
    );
  }

  /// This operation performs no filesystem mutation.
  ///
  /// Example:
  /// ```dart
  /// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
  /// import 'package:rudra_target_inspection/rudra_target_inspection.dart';
  ///
  /// Future<void> main() async {
  ///   final inspector = MacOsTargetInspector(); // returns: MacOsTargetInspector
  ///
  ///   final entry = await inspector.inspect(TargetPath('/tmp/example.txt'));
  ///   // returns: FilesystemEntry
  ///
  ///   print(entry.metadata.logical_size_bytes);
  ///   // prints: the entry’s logical size in bytes or null when unavailable
  /// }
  /// ```
  @override
  Future<FilesystemEntry> inspect(TargetPath path) async {
    late final DarwinStatSnapshot snapshot;

    try {
      snapshot = _native.inspect(path.value);
    } on ArgumentError catch (error) {
      throw TargetInspectionException(
        code: TargetInspectionErrorCode.invalidPath,
        operation: TargetInspectionOperation.inspect,
        path: path,
        message: 'Invalid absolute macOS inspection path.',
        cause: error,
      );
    } on FileSystemException catch (error) {
      throw TargetInspectionException(
        code: _translate_errno(error.osError?.errorCode),
        operation: TargetInspectionOperation.inspect,
        path: path,
        message: 'macOS could not inspect the filesystem entry.',
        cause: error,
      );
    }

    return MacOsInspectionMapper.entry(path, snapshot);
  }

  /// Lazily enumerates immediate children of a macOS directory.
  ///
  /// The returned stream is single-subscription. No directory
  /// descriptor is opened until a listener subscribes.
  ///
  /// Enumeration:
  /// - Is non-recursive and unordered.
  /// - Does not inspect child metadata.
  /// - Does not follow the final directory symbolic link.
  /// - Omits synthetic "." and ".." entries.
  /// - Preserves the requested parent path spelling.
  /// - Performs no filesystem modifications.
  ///
  /// A native directory cursor is closed after normal completion,
  /// failure, or cancellation. Cancellation cannot interrupt an
  /// individual synchronous native readdir call.
  ///
  /// Each emitted path is an observation, not a stable reference
  /// to a filesystem object. Concurrent directory renames or
  /// replacements can make emitted paths stale immediately.
  ///
  /// Failures produce a [TargetInspectionException] stream error
  /// using [TargetInspectionOperation.listDirectory].
  ///
  /// Already emitted entries remain partial observations if
  /// enumeration subsequently fails.
  ///
  /// This operation does not establish session-root containment.
  /// Intermediate symbolic links may still be traversed by macOS.
  ///
  /// Example:
  /// ```dart
  /// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
  /// import 'package:rudra_target_inspection/rudra_target_inspection.dart';
  ///
  /// Future<void> main() async {
  ///   final inspector = MacOsTargetInspector(); // returns: MacOsTargetInspector
  ///
  ///   await for (final child in inspector.list_directory(TargetPath('/tmp'))) {
  ///     print(child.value); // prints: each immediate child’s target-native path
  ///   }
  /// }
  /// ```
  @override
  Stream<TargetPath> list_directory(TargetPath path) async* {
    DarwinDirectoryCursor? cursor;

    TargetInspectionException? failure;
    StackTrace? failure_stack;

    try {
      try {
        // Native open is intentionally deferred until subscription.
        // O_DIRECTORY and O_NOFOLLOW protect the final component.
        final active_cursor = _directory_reader.open(path.value);
        cursor = active_cursor;

        while (true) {
          final child_name = active_cursor.next_name();

          if (child_name == null) {
            break;
          }

          // Avoid introducing a double separator under filesystem
          // root while preserving the caller's original spelling.
          final child_path = path.value == '/'
              ? '/$child_name'
              : '${path.value}/$child_name';

          // Yielding permits backpressure and cancellation.
          yield TargetPath(child_path);
        }
      } on ArgumentError catch (error, stack) {
        failure = TargetInspectionException(
          code: TargetInspectionErrorCode.invalidPath,
          operation: TargetInspectionOperation.listDirectory,
          path: path,
          message: 'Invalid absolute macOS directory path.',
          cause: error,
        );

        failure_stack = stack;
      } on FileSystemException catch (error, stack) {
        failure = _directory_failure(error, path, during_open: cursor == null);

        failure_stack = stack;
      }
    } finally {
      if (cursor != null) {
        try {
          cursor.close();
        } on FileSystemException catch (error, stack) {
          // Closing can fail too. Do not discard an earlier
          // enumeration error in favor of a cleanup failure.
          failure ??= _directory_failure(error, path, during_open: false);

          failure_stack ??= stack;
        }
      }
    }

    // Emit the terminal failure after releasing native resources.
    // A successful enumeration reaches this point without error.
    if (failure != null) {
      Error.throwWithStackTrace(failure, failure_stack!);
    }
  }

  /// Reads the stored destination of a macOS symbolic link.
  ///
  /// [path] must be an absolute macOS path without a trailing
  /// separator, except for the filesystem root.
  ///
  /// The returned [TargetPath] contains the destination exactly
  /// as stored and decoded by the native reader. It may be
  /// absolute or relative.
  ///
  /// This operation:
  /// - Does not resolve the destination.
  /// - Does not require the destination to exist.
  /// - Does not follow the final symbolic link.
  /// - Does not modify filesystem contents.
  ///
  /// Native readlink() is used directly rather than performing
  /// a separate inspection first. This avoids introducing an
  /// unnecessary check/use race.
  ///
  /// A non-symbolic-link entry produces
  /// [TargetInspectionErrorCode.notSymbolicLink].
  ///
  /// Invalid input paths produce
  /// [TargetInspectionErrorCode.invalidPath].
  ///
  /// Other native failures use the existing Darwin errno
  /// translation. Unknown failures become
  /// [TargetInspectionErrorCode.ioFailure].
  ///
  /// Every failure uses
  /// [TargetInspectionOperation.readSymbolicLink] and preserves
  /// the original requested [TargetPath].
  ///
  /// Native exceptions are retained as diagnostic causes.
  ///
  /// This operation is asynchronous at the contract boundary,
  /// but native readlink() executes synchronously and may
  /// briefly block the calling isolate.
  ///
  /// Intermediate symbolic links may still be traversed.
  /// This operation does not establish session-root containment
  /// or authorize any future cleanup operation.
  ///
  /// Example:
  /// ```dart
  /// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
  /// import 'package:rudra_target_inspection/rudra_target_inspection.dart';
  ///
  /// Future<void> main() async {
  ///   final inspector = MacOsTargetInspector(); // returns: MacOsTargetInspector
  ///
  ///   final destination = await inspector.read_symbolic_link(
  ///     TargetPath('/tmp/cache-link'),
  ///   ); // returns: TargetPath
  ///
  ///   print(destination.value); // prints: the observed stored symbolic-link destination
  /// }
  /// ```
  @override
  Future<TargetPath> read_symbolic_link(TargetPath path) async {
    late final String destination;

    try {
      // readlink() observes the final symbolic link without
      // following its stored destination.
      destination = _symbolic_link_reader.read_target(path.value);
    } on ArgumentError catch (error) {
      throw TargetInspectionException(
        code: TargetInspectionErrorCode.invalidPath,
        operation: TargetInspectionOperation.readSymbolicLink,
        path: path,
        message: 'Invalid absolute macOS symbolic-link path.',
        cause: error,
      );
    } on FileSystemException catch (error) {
      final error_number = error.osError?.errorCode;

      // For readlink(), EINVAL identifies an entry that is not
      // a symbolic link. This differs from the generic inspect()
      // interpretation of EINVAL as invalidPath.
      final code = error_number == _errno_invalid_argument
          ? TargetInspectionErrorCode.notSymbolicLink
          : _translate_errno(error_number);

      throw TargetInspectionException(
        code: code,
        operation: TargetInspectionOperation.readSymbolicLink,
        path: path,
        message: 'macOS could not read the symbolic-link destination.',
        cause: error,
      );
    }

    // Relative destinations are valid contract values.
    // TargetPath deliberately does not canonicalize or resolve them.
    return TargetPath(destination);
  }

  /// Converts a native directory failure into a contract error.
  ///
  /// Uses the existing Darwin errno translation shared with
  /// [inspect], without relying on diagnostic message parsing.
  ///
  /// When open() reports ELOOP, a read-only lstat observation
  /// distinguishes a final symbolic link from an intermediate
  /// symbolic-link cycle where possible.
  ///
  /// A final symbolic link maps to notDirectory, as required
  /// by [TargetInspector]. A path-resolution cycle maps to
  /// symbolicLinkLoop.
  ///
  /// The additional lstat is observational and may itself race
  /// with concurrent filesystem changes. It never authorizes
  /// traversal or cleanup.
  ///
  /// The original native error remains the diagnostic cause.
  TargetInspectionException _directory_failure(
    FileSystemException error,
    TargetPath path, {
    required bool during_open,
  }) {
    final error_number = error.osError?.errorCode;
    var code = _translate_errno(error_number);

    if (during_open && error_number == _errno_symbolic_link_loop) {
      try {
        final observation = _native.inspect(path.value);

        if (observation.type == DarwinFileType.symbolic_link) {
          code = TargetInspectionErrorCode.notDirectory;
        }
      } on FileSystemException {
        // Preserve the original open failure classification
        // when another read-only observation is unavailable.
      } on ArgumentError {
        // An invalid follow-up observation must not replace
        // the original native failure.
      }
    }

    return TargetInspectionException(
      code: code,
      operation: TargetInspectionOperation.listDirectory,
      path: path,
      message: 'macOS could not enumerate the requested directory.',
      cause: error,
    );
  }

  /// Translates known Darwin errno values into Rudra error codes.
  ///
  /// This method never parses native exception messages.
  ///
  /// Unrecognized and unavailable errno values map to ioFailure,
  /// preserving the original exception separately as the cause.
  static TargetInspectionErrorCode _translate_errno(int? error_number) {
    return MacOsInspectionMapper.error_code(error_number);
  }
}
