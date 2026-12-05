import '../filesystem_entry.dart';

/// Represents a verified native directory traversal resource.
///
/// Child access is relative to the established native directory,
/// never through reconstructed absolute child paths.
///
/// Enumeration is incremental and begins only when requested.
/// One resource owns one native directory descriptor and its
/// associated enumeration cursor, when created.
///
/// Operations must verify applicable ancestor relationships
/// before accepting filesystem observations or further descent.
///
/// Supply an acquired directory handle and finish using it before closing it.
///
/// ```dart
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
///
/// Future<void> main() async {
///   Future<void> read_directory(TraversalDirectory directory) async {
///     final entry = await directory.inspect_child('projects'); // returns: FilesystemEntry
///     final child = await directory.open_directory('projects', expected: entry);
///     // returns: TraversalDirectory
///
///     try {
///       print(await child.next_name()); // prints: the next child name or null at exhaustion
///     } finally {
///       await child.dispose();
///     }
///   }
/// }
/// ```
abstract interface class TraversalDirectory {
  /// Verified immutable directory observation.
  FilesystemEntry get entry;

  /// Verifies original immediate declaration [names].
  ///
  /// Native alias ambiguity must be rejected rather than
  /// silently changing lexical selection.
  ///
  /// Absent names are permitted. Implementations may obtain
  /// native name-equivalence evidence but must not enumerate
  /// unrelated siblings or inspect their content metadata.
  ///
  /// Throws a typed inspection exception when native spelling
  /// cannot be verified.
  Future<void> verify_declared_names(Iterable<String> names);

  /// Returns the next immediate child name.
  ///
  /// Does not inspect child metadata or follow symbolic links.
  ///
  /// Returns null only after successful end-of-directory.
  /// Enumeration failures propagate as typed exceptions.
  Future<String?> next_name();

  /// Inspects the immediate child identified by [name].
  ///
  /// Does not follow symbolic links or recursively inspect content.
  ///
  /// Foreign-filesystem observations may be returned so the
  /// caller can classify an expected boundary exclusion.
  Future<FilesystemEntry> inspect_child(String name);

  /// Opens a verified immediate child directory.
  ///
  /// [name] identifies one child component.
  /// [expected] contains the previously observed directory identity.
  ///
  /// Rejects replacement, symbolic links, unknown identity and
  /// foreign filesystem boundaries.
  ///
  /// Returns an independently owned directory resource.
  /// The caller must dispose the returned resource.
  ///
  /// Failed acquisition releases newly acquired resources or
  /// explicitly reports disposal failure.
  Future<TraversalDirectory> open_directory(
    String name, {
    required FilesystemEntry expected,
  });

  /// Releases the owned native directory resource.
  ///
  /// Descendants must have been disposed first.
  ///
  /// Repeated successful disposal has no additional effect.
  /// Unconfirmed native release must propagate.
  Future<void> dispose();
}
