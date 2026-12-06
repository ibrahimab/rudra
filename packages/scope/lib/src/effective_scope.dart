import 'package:rudra_target_contracts/rudra_target_contracts.dart';

import 'requested_scope.dart';
import 'scope_branch.dart';
import 'scope_selection.dart';

/// Immutable resolved filesystem traversal scope.
///
/// Effective declarations represent meaningful selection
/// transitions rather than actual filesystem contents.
///
/// The original requested scope is retained as provenance.
/// Original declaration spellings also remain available for
/// native alias verification.
///
/// Example:
/// ```dart
/// final requested_scope = RequestedScope.explicit(
///   base: TargetPath('/workspace'),
///   path_semantics: const PosixTargetPathSemantics(),
///   selections: [],
/// );
/// final effective_scope = const TreeShaker().shake(requested_scope);
/// // returns: EffectiveScope
/// final branch = effective_scope.root.child('projects').child('cache');
/// // returns: ScopeBranch
///
/// assert(branch.state == ScopeSelectionState.excluded);
/// ```
final class EffectiveScope {
  /// Creates an immutable resolved scope.
  ///
  /// [requested] supplies original selection intent.
  /// [root] supplies the resolved sparse branch hierarchy.
  /// [declarations] contains the effective selection transitions.
  ///
  /// This constructor is intended for scope resolution
  /// implementations. It performs no filesystem operations.
  EffectiveScope({
    required this.requested,
    required this.root,
    required Iterable<ScopeSelection> declarations,
  }) : declarations = List<ScopeSelection>.unmodifiable(declarations),
       _declared_names = _index_declared_names(requested);

  /// Original immutable selection intent.
  final RequestedScope requested;

  /// Resolved effective base branch.
  final ScopeBranch root;

  /// Immutable effective selection declarations.
  final List<ScopeSelection> declarations;

  /// Original declaration names indexed by lexical parent.
  ///
  /// This index contains no discovered filesystem contents.
  final Map<String, List<String>> _declared_names;

  /// Requested absolute base path.
  TargetPath get base => requested.base;

  /// Lexical semantics used during scope resolution.
  TargetPathSemantics get path_semantics => requested.path_semantics;

  /// Whether the effective scope contains no selected entries.
  bool get is_empty => !root.has_inclusion;

  /// Returns original immediate declaration names under [directory].
  ///
  /// Includes redundant declarations solely for native spelling
  /// verification. These do not become effective selections.
  List<String> declared_names_for(TargetPath directory) {
    return _declared_names[directory.value] ?? const [];
  }

  /// Returns equivalent explicit selection intent.
  ///
  /// The result contains only effective declarations.
  ///
  /// This is useful for verifying tree-shaking idempotence.
  /// It does not preserve original declaration provenance.
  RequestedScope to_requested() {
    return RequestedScope.explicit(
      base: base,
      path_semantics: path_semantics,
      selections: declarations,
    );
  }

  /// Indexes original declaration names by their lexical parent.
  ///
  /// Retaining original spellings prevents tree shaking from
  /// concealing ambiguous native aliases between declarations.
  static Map<String, List<String>> _index_declared_names(
    RequestedScope requested,
  ) {
    final index = <String, Set<String>>{};
    final semantics = requested.path_semantics;

    for (final selection in requested.selections) {
      var parent = requested.base;

      final components = semantics.relative_components(
        requested.base,
        selection.path,
      );

      for (final component in components) {
        index.putIfAbsent(parent.value, () => <String>{}).add(component);

        parent = semantics.child(parent, component);
      }
    }

    return Map<String, List<String>>.unmodifiable({
      for (final entry in index.entries)
        entry.key: List<String>.unmodifiable(entry.value.toList()..sort()),
    });
  }
}
