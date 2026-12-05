import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';

import '../mac_os_inspection_mapper.dart';
import 'darwin_name_reader.dart';
import 'darwin_traversal_resource.dart';
import 'mac_os_traversal_anchor.dart';

/// Implements verified descriptor-relative macOS directory access.
///
/// Each descendant retains its established parent relationship.
/// Native metadata acquisition never reconstructs an absolute
/// descendant path for filesystem access.
///
/// Absolute descendant paths are used only for portable
/// observations and diagnostics.
///
/// Supply a directory acquired by the macOS traversal adapter. The example uses
/// its existing native handle.
///
/// ```dart
/// import 'package:rudra_target_inspection/src/macos/traversal/mac_os_traversal_directory.dart';
///
/// Future<void> main() async {
///   Future<void> read_directory(MacOsTraversalDirectory directory) async {
///     final observed = await directory.inspect_child('projects'); // returns: FilesystemEntry
///     final child = await directory.open_directory(
///       'projects',
///       expected: observed,
///     ); // returns: TraversalDirectory
///
///     try {
///       print(await child.next_name()); // prints: the next child name or null at exhaustion
///     } finally {
///       await child.dispose();
///     }
///   }
/// }
/// ```
final class MacOsTraversalDirectory implements TraversalDirectory {
  /// Creates a verified directory resource.
  ///
  /// [anchor] supplies established root verification.
  /// [resource] transfers ownership of the directory resource
  /// to this directory or its root owner.
  /// [snapshot] contains the established native directory identity.
  /// [entry] supplies its portable immutable observation.
  /// [name_reader] supplies native declaration spelling evidence.
  /// [parent] and [name] identify the immediate ancestor relationship
  /// for a descendant directory.
  ///
  /// Construction does not begin directory enumeration.
  MacOsTraversalDirectory({
    required this.anchor,
    required this.resource,
    required this.snapshot,
    required this.entry,
    required DarwinNameReader name_reader,
    this.parent,
    this.name,
  }) : _name_reader = name_reader {
    if ((parent == null) != (name == null)) {
      throw ArgumentError('Incomplete directory parent relationship.');
    }
  }

  /// Strict target-native lexical path semantics.
  static const _semantics = PosixTargetPathSemantics();

  /// Established root verification evidence.
  final MacOsTraversalAnchor anchor;

  /// Owned or root-managed native directory resource.
  final DarwinTraversalResource resource;

  /// Established native directory identity.
  final DarwinStatSnapshot snapshot;

  /// Portable immutable directory observation.
  @override
  final FilesystemEntry entry;

  /// Borrowed immediate parent directory, when applicable.
  final MacOsTraversalDirectory? parent;

  /// Immediate directory name within its parent.
  final String? name;

  /// Native declaration spelling verification capability.
  final DarwinNameReader _name_reader;

  /// Verifies native spelling evidence for immediate [names].
  ///
  /// No general directory enumeration is performed.
  ///
  /// A native name differing from the declared spelling is
  /// treated as ambiguous rather than silently accepted.
  @override
  Future<void> verify_declared_names(Iterable<String> names) async {
    const operation = TargetInspectionOperation.verifyTraversal;

    MacOsInspectionMapper.perform<void>(entry.path, operation, () {
      _verify_chain();

      for (final name in names) {
        final path = _semantics.child(entry.path, name);

        final actual = _name_reader.read_name(
          resource.descriptor,
          name,
          path: path.value,
        );

        if (actual != null && actual != name) {
          throw TargetInspectionException(
            code: TargetInspectionErrorCode.ambiguousPath,
            operation: operation,
            path: path,
            message: 'Native entry spelling differs from its declaration.',
          );
        }
      }

      _verify_chain();
    });
  }

  /// Reads the next immediate directory entry name.
  ///
  /// Verifies the established ancestor chain before and after
  /// native enumeration.
  @override
  Future<String?> next_name() async {
    return MacOsInspectionMapper.perform(
      entry.path,
      TargetInspectionOperation.listDirectory,
      () {
        _verify_chain();

        final child = resource.next_name();

        _verify_chain();

        return child;
      },
    );
  }

  /// Obtains portable facts for one immediate child.
  ///
  /// Native inspection is relative to the established descriptor
  /// and does not follow the child's symbolic-link destination.
  @override
  Future<FilesystemEntry> inspect_child(String name) async {
    final path = _semantics.child(entry.path, name);

    return MacOsInspectionMapper.perform(
      path,
      TargetInspectionOperation.inspect,
      () {
        _verify_chain();

        final observed = anchor.verifier.metadata.inspect_relative(
          resource.descriptor,
          name,
          path: path.value,
        );

        _verify_chain();

        return MacOsInspectionMapper.entry(path, observed);
      },
    );
  }

  /// Opens a verified immediate child directory.
  ///
  /// [expected] must identify the previously inspected directory.
  ///
  /// Native acquisition revalidates the actual opened object,
  /// its parent relationship and the established filesystem
  /// boundary before returning the resource.
  @override
  Future<TraversalDirectory> open_directory(
    String name, {
    required FilesystemEntry expected,
  }) async {
    final path = _semantics.child(entry.path, name);

    return MacOsInspectionMapper.perform(
      path,
      TargetInspectionOperation.openTraversalDirectory,
      () {
        _verify_chain();

        final observed = anchor.verifier.metadata.inspect_relative(
          resource.descriptor,
          name,
          path: path.value,
        );

        _validate_descent(path, expected, observed);

        return _open_verified_child(path, name, observed);
      },
    );
  }

  /// Releases the owned native directory resource.
  ///
  /// The traversal caller must dispose descendants first.
  @override
  Future<void> dispose() async {
    anchor.verifier.release_resources([resource], path: entry.path);
  }

  /// Validates the current child against its expected observation.
  ///
  /// Native identity, directory kind and filesystem membership
  /// are mandatory independently of SDK policy decisions.
  void _validate_descent(
    TargetPath path,
    FilesystemEntry expected,
    DarwinStatSnapshot observed,
  ) {
    const operation = TargetInspectionOperation.openTraversalDirectory;

    anchor.verifier.require_identity(observed, path, operation: operation);

    final current = MacOsInspectionMapper.entry(path, observed);

    if (expected.metadata.identity == null) {
      throw TargetInspectionException(
        code: TargetInspectionErrorCode.identityUnavailable,
        operation: operation,
        path: path,
        message: 'Expected directory identity is unavailable.',
      );
    }

    if (!_semantics.is_same_path(path, expected.path) ||
        expected.kind != FilesystemEntryKind.directory ||
        current.kind != FilesystemEntryKind.directory ||
        current.metadata.identity != expected.metadata.identity) {
      throw TargetInspectionException(
        code: TargetInspectionErrorCode.identityChanged,
        operation: operation,
        path: path,
        message: 'Previously inspected directory was replaced.',
      );
    }

    if (observed.device_id != anchor.snapshot.device_id) {
      throw TargetInspectionException(
        code: TargetInspectionErrorCode.filesystemBoundaryChanged,
        operation: operation,
        path: path,
        message: 'Directory does not belong to the established filesystem.',
      );
    }
  }

  /// Acquires and verifies the native child directory.
  ///
  /// [path] supplies diagnostic and observation context.
  /// [name] supplies the immediate native child component.
  /// [observed] supplies the verified native directory identity.
  ///
  /// Failed acquisition releases the new resource.
  MacOsTraversalDirectory _open_verified_child(
    TargetPath path,
    String name,
    DarwinStatSnapshot observed,
  ) {
    final child = anchor.verifier.open_verified_directory(
      parent: resource,
      name: name,
      path: path,
      expected: observed,
    );

    try {
      _verify_chain();

      anchor.verifier.verify_directory_edge(
        parent: resource,
        resource: child,
        name: name,
        path: path,
        expected: observed,
      );

      return MacOsTraversalDirectory(
        anchor: anchor,
        resource: child,
        snapshot: observed,
        entry: MacOsInspectionMapper.entry(path, observed),
        name_reader: _name_reader,
        parent: this,
        name: name,
      );
    } catch (error) {
      anchor.verifier.release_resources(
        [child],
        path: path,
        execution_error: error,
      );

      rethrow;
    }
  }

  /// Revalidates the root and every established ancestor edge.
  ///
  /// Traversal stops when an observed directory has been
  /// replaced or moved away from its expected relationship.
  ///
  /// Verification is not atomic across the complete chain.
  /// Concurrent changes between verification operations remain
  /// possible and must not be represented as snapshot semantics.
  void _verify_chain() {
    anchor.verify();

    MacOsTraversalDirectory? current = this;

    while (current != null) {
      final ancestor = current.parent;

      if (ancestor == null) {
        break;
      }

      anchor.verifier.verify_directory_edge(
        parent: ancestor.resource,
        resource: current.resource,
        name: current.name!,
        path: current.entry.path,
        expected: current.snapshot,
      );

      current = ancestor;
    }
  }
}
