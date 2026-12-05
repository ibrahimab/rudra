import 'package:rudra_scope/rudra_scope.dart';

import 'declaration_hierarchy.dart';
import 'declaration_node.dart';

/// Resolves and reduces filesystem selection declarations.
///
/// Tree shaking is pure, deterministic, order-independent and
/// idempotent over effective selection declarations.
///
/// It performs no filesystem I/O and does not construct an
/// inventory of actual filesystem contents.
///
/// Use a requested scope built with the lexical path semantics of the chosen
/// target.
///
/// ```dart
/// import 'package:rudra_scope/rudra_scope.dart';
/// import 'package:rudra_tree_shaking/rudra_tree_shaking.dart';
///
/// void resolve_scope(RequestedScope requested_scope) {
///   const shaker = TreeShaker(); // returns: TreeShaker
///   final effective_scope = shaker.shake(requested_scope); // returns: EffectiveScope
///
///   print(effective_scope.declarations.length);
///   // prints: the number of effective selection declarations
/// }
/// ```
final class TreeShaker {
  /// Creates a stateless filesystem tree-shaking capability.
  const TreeShaker();

  /// Resolves [requested] into an immutable effective scope.
  ///
  /// Returns only meaningful selection transitions together
  /// with the structural branches required to reach them.
  ///
  /// Original selection provenance remains available.
  EffectiveScope shake(RequestedScope requested) {
    final hierarchy = DeclarationHierarchy(requested);
    final nodes = hierarchy.nodes;

    _resolve_inheritance(nodes);
    _reduce_hierarchy(nodes);

    return EffectiveScope(
      requested: requested,
      root: hierarchy.root.effective,
      declarations: _collect_transitions(hierarchy.root),
    );
  }

  /// Resolves inclusion for every declaration node.
  ///
  /// [nodes] must retain parent-before-descendant ordering.
  ///
  /// An unspecified node inherits its parent's resolved
  /// selection. The base inherits exclusion by default.
  void _resolve_inheritance(List<DeclarationNode> nodes) {
    for (final node in nodes) {
      node.included = node.declaration ?? node.inherited;
    }
  }

  /// Reduces the declaration hierarchy from descendants upward.
  ///
  /// A child whose selection matches its parent is retained
  /// only when it provides access to another meaningful
  /// descendant transition.
  void _reduce_hierarchy(List<DeclarationNode> nodes) {
    for (final node in nodes.reversed) {
      final children = <String, ScopeBranch>{};

      for (final entry in node.children.entries) {
        final child = entry.value.effective;

        // Reduce descendants first so an inherited selection still preserves
        // its branch when a deeper declaration re-includes or excludes a path.
        if (_is_required_branch(node, child)) {
          children[entry.key] = child;
        }
      }

      node.effective = ScopeBranch(
        included: node.included,
        explicitly_included: node.included && node.changes_selection,
        children: children,
      );
    }
  }

  /// Determines whether [child] carries a meaningful transition.
  ///
  /// Structural ancestors remain necessary when a descendant
  /// changes selection even if the ancestor itself does not.
  bool _is_required_branch(DeclarationNode parent, ScopeBranch child) {
    return child.included != parent.included || child.children.isNotEmpty;
  }

  /// Collects effective transitions in deterministic path order.
  ///
  /// An explicit stack avoids recursive Dart method calls for
  /// deeply nested declaration hierarchies.
  List<ScopeSelection> _collect_transitions(DeclarationNode root) {
    final declarations = <ScopeSelection>[];
    final pending = <DeclarationNode>[root];

    while (pending.isNotEmpty) {
      final node = pending.removeLast();

      if (node.changes_selection) {
        declarations.add(
          node.included
              ? ScopeSelection.include(node.path)
              : ScopeSelection.exclude(node.path),
        );
      }

      pending.addAll(node.children.values.toList().reversed);
    }

    return declarations;
  }
}
