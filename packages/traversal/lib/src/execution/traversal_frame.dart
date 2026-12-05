import 'package:rudra_scope/rudra_scope.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';

import 'traversal_candidate.dart';

/// Retains the position and resources of one directory visit.
///
/// Explicitly selected branches are visited directly before
/// general enumeration. Partially selected directories never
/// enter general enumeration.
///
/// Supply the open directory and the effective selection node for that same
/// branch.
///
/// ```dart
/// import 'package:rudra_scope/rudra_scope.dart';
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
/// import 'package:rudra_traversal/src/execution/traversal_frame.dart';
///
/// Future<void> main() async {
///   Future<void> visit_frame(
///     TraversalDirectory directory,
///     ScopeBranch selected_branch,
///   ) async {
///     final frame = TraversalFrame(
///       directory: directory,
///       branch: selected_branch,
///       depth: 0,
///       owns_directory: false,
///       declared_names: const [],
///     ); // returns: TraversalFrame
///
///     final candidate = await frame.next_candidate(); // returns: TraversalCandidate or null
///   }
/// }
/// ```
final class TraversalFrame {
  /// Creates a directory traversal frame.
  ///
  /// [directory] supplies verified native access.
  /// [branch] supplies the applicable effective selection.
  /// [depth] identifies its depth relative to the base.
  /// [owns_directory] identifies whether this frame must
  /// dispose the directory resource.
  /// [declared_names] supplies original lexical declarations
  /// requiring native spelling verification.
  ///
  /// Construction performs no directory enumeration.
  TraversalFrame({
    required this.directory,
    required this.branch,
    required this.depth,
    required this.owns_directory,
    required Iterable<String> declared_names,
  }) : declared_names = List<String>.unmodifiable(declared_names),
       _selected_children = branch.children.entries
           .where((entry) => entry.value.requires_explicit_visit)
           .iterator;

  /// Native directory associated with this visit.
  final TraversalDirectory directory;

  /// Effective selection applicable to the directory.
  final ScopeBranch branch;

  /// Directory depth relative to the requested base.
  final int depth;

  /// Whether native resource ownership belongs to this frame.
  final bool owns_directory;

  /// Original declaration names requiring native verification.
  final List<String> declared_names;

  /// Iterator over directly selected descendant branches.
  final Iterator<MapEntry<String, ScopeBranch>> _selected_children;

  /// Whether directly selected branches have been exhausted.
  bool _selected_finished = false;

  /// Whether general enumeration reached successful EOF.
  bool _enumeration_finished = false;

  /// Reports whether directory enumeration reached normal EOF.
  bool get enumeration_finished => _enumeration_finished;

  /// Returns the next child candidate.
  ///
  /// Explicitly selected branches are returned without native
  /// directory enumeration.
  ///
  /// General enumeration occurs only for an included directory.
  /// Returns null when the required visit has ended.
  Future<TraversalCandidate?> next_candidate() async {
    if (!_selected_finished) {
      if (_selected_children.moveNext()) {
        return TraversalCandidate.selected(_selected_children.current.key);
      }

      _selected_finished = true;
    }

    if (!branch.included || _enumeration_finished) {
      return null;
    }

    final name = await directory.next_name();

    if (name == null) {
      _enumeration_finished = true;
      return null;
    }

    return TraversalCandidate.discovered(name);
  }

  /// Determines whether [candidate] was already visited directly.
  ///
  /// Explicitly selected branches must not be visited again
  /// when subsequently encountered through general enumeration.
  bool was_visited_directly(TraversalCandidate candidate) {
    return !candidate.is_explicit &&
        (branch.children[candidate.name]?.requires_explicit_visit ?? false);
  }
}
