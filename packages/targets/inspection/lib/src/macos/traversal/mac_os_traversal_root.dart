import 'package:rudra_target_contracts/rudra_target_contracts.dart';

import '../mac_os_inspection_mapper.dart';
import 'darwin_name_reader.dart';
import 'darwin_traversal_resource.dart';
import 'mac_os_traversal_anchor.dart';
import 'mac_os_traversal_directory.dart';

/// Owns the resources establishing a native macOS traversal root.
///
/// Supporting parent descriptors and the root directory
/// resource remain owned until explicit disposal.
///
/// Supply a configured macOS traversal adapter and an existing directory on its
/// target.
///
/// ```dart
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
///
/// Future<void> main() async {
///   Future<void> open_root(TargetTraversal target) async {
///     final root = await target.establish_root(
///       TargetPath('/workspace'),
///       directory_budget: 64,
///     ); // returns: TraversalRoot
///
///     try {
///       await root.verify();
///     } finally {
///       await root.dispose();
///     }
///   }
/// }
/// ```
final class MacOsTraversalRoot implements TraversalRoot {
  /// Creates an owner for established native root evidence.
  ///
  /// [anchor] supplies verified root and parent relationships.
  /// [name_reader] supplies native declaration spelling evidence.
  ///
  /// Ownership of the anchor's retained resources transfers
  /// to this root.
  MacOsTraversalRoot({
    required this.anchor,
    required DarwinNameReader name_reader,
  }) : entry = MacOsInspectionMapper.entry(
         anchor.requested_path,
         anchor.snapshot,
       ) {
    final root_resource = anchor.directory;

    if (root_resource != null) {
      directory = MacOsTraversalDirectory(
        anchor: anchor,
        resource: root_resource,
        snapshot: anchor.snapshot,
        entry: entry,
        name_reader: name_reader,
      );
    } else {
      directory = null;
    }
  }

  /// Established native root verification evidence.
  final MacOsTraversalAnchor anchor;

  /// Portable immutable root observation.
  @override
  final FilesystemEntry entry;

  /// Borrowed directory capability supplied by this root.
  @override
  late final TraversalDirectory? directory;

  /// Original requested absolute path.
  @override
  TargetPath get requested_path => anchor.requested_path;

  /// Established root path after native ancestor resolution.
  @override
  TargetPath get established_path => anchor.established_path;

  /// Number of retained native directory resources.
  @override
  int get directory_resources => _resources.length;

  /// Native resources in acquisition order.
  List<DarwinTraversalResource> get _resources => [
    if (anchor.parent != null) anchor.parent!,
    if (anchor.directory != null) anchor.directory!,
  ];

  /// Revalidates the established root identity.
  @override
  Future<void> verify() async {
    anchor.verify();
  }

  /// Releases the root and supporting parent resources.
  ///
  /// Descendants must be disposed before invoking this method.
  /// Native release failures propagate.
  @override
  Future<void> dispose() async {
    anchor.verifier.release_resources(_resources, path: requested_path);
  }
}
