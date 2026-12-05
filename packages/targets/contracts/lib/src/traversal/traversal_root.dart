import '../filesystem_entry.dart';
import '../target_path.dart';
import 'traversal_directory.dart';

/// Owns the resources establishing one verified filesystem root.
///
/// Requested path spelling and established native location
/// remain distinguishable.
///
/// A regular-file root does not supply directory enumeration.
///
/// Supply a root returned by TargetTraversal.open_root. Its owner must release
/// it even when inspection fails.
///
/// ```dart
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
///
/// Future<void> main() async {
///   Future<void> close_root(TraversalRoot root) async {
///     try {
///       await root.verify();
///       print(root.established_path.value); // prints: the established native root path
///     } finally {
///       await root.dispose();
///     }
///   }
/// }
/// ```
abstract interface class TraversalRoot {
  /// Original requested absolute path.
  TargetPath get requested_path;

  /// Native location established during root verification.
  TargetPath get established_path;

  /// Verified immutable root observation.
  ///
  /// Filesystem identity must be available.
  FilesystemEntry get entry;

  /// Number of retained native directory resources.
  ///
  /// Includes supporting descriptors owned by this root.
  int get directory_resources;

  /// Borrowed root directory resource, when applicable.
  ///
  /// Ownership remains with this root. Consumers must not
  /// independently dispose this borrowed resource.
  TraversalDirectory? get directory;

  /// Revalidates the established root identity and location.
  ///
  /// Throws a typed inspection exception when identity or
  /// containment cannot be verified.
  ///
  /// Does not establish atomic filesystem snapshot semantics.
  Future<void> verify();

  /// Releases every resource owned by this root.
  ///
  /// Descendant directory resources must be disposed first.
  ///
  /// Repeated successful disposal has no additional effect.
  /// Unconfirmed release must propagate as a typed failure.
  Future<void> dispose();
}
