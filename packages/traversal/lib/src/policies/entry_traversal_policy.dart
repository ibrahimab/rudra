import 'package:rudra_scope/rudra_scope.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';

/// Determines filesystem observation and descent eligibility.
///
/// The policy does not interpret analytical relevance or
/// cleanup potential.
///
/// `entry` is the metadata observed on the target. `selected_branch` is the
/// effective scope branch for that entry.
///
/// Example:
/// ```dart
/// const policy = EntryTraversalPolicy();
///
/// final descend = policy.may_descend(entry, selected_branch);
/// // returns: whether the entry and the selected branch permit descent
/// ```
final class EntryTraversalPolicy {
  /// Creates the mandatory filesystem entry policy.
  const EntryTraversalPolicy();

  /// Determines whether [branch] requires an entry observation.
  ///
  /// Partially selected ancestors are not observed merely
  /// because they are required for native access.
  bool may_observe(ScopeBranch branch) {
    return branch.included;
  }

  /// Determines whether [entry] may be descended into.
  ///
  /// [branch] identifies the applicable effective selection.
  ///
  /// Symbolic links and other non-directory entries are never
  /// eligible for directory descent.
  bool may_descend(FilesystemEntry entry, ScopeBranch branch) {
    return entry.kind == FilesystemEntryKind.directory && branch.has_inclusion;
  }

  /// Determines whether selected descendants are inaccessible
  /// because [entry] is not a directory.
  ///
  /// Such an entry must not silently conceal an explicitly
  /// requested descendant branch.
  bool blocks_selected_descendants(FilesystemEntry entry, ScopeBranch branch) {
    return entry.kind != FilesystemEntryKind.directory &&
        branch.has_selected_descendant;
  }
}
