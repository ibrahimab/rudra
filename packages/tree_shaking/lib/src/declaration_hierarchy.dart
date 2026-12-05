import 'package:rudra_scope/rudra_scope.dart';

import 'declaration_node.dart';

/// Constructs a sparse hierarchy exclusively from declarations.
///
/// Nodes represent supplied paths and their lexical ancestors.
/// No filesystem discovery occurs.
///
/// Use a requested scope built with the lexical path semantics of the chosen
/// target.
///
/// ```dart
/// import 'package:rudra_scope/rudra_scope.dart';
/// import 'package:rudra_tree_shaking/src/declaration_hierarchy.dart';
///
/// void resolve_scope(RequestedScope requested_scope) {
///   final hierarchy = DeclarationHierarchy(requested_scope); // returns: DeclarationHierarchy
///
///   print(hierarchy.root.path.value); // prints: the requested scope’s base path
///   print(hierarchy.nodes.length); // prints: the number of nodes in the declaration hierarchy
/// }
/// ```
final class DeclarationHierarchy {
  /// Constructs the declaration hierarchy for [requested].
  ///
  /// Parent nodes always precede their descendants in [nodes],
  /// allowing iterative inheritance resolution and reduction.
  DeclarationHierarchy(RequestedScope requested)
    : root = DeclarationNode(path: requested.base) {
    _nodes.add(root);

    if (requested.includes_entire_base) {
      root.declaration = true;
    }

    for (final selection in requested.selections) {
      _insert(requested, selection);
    }
  }

  /// Base of the lexical declaration hierarchy.
  final DeclarationNode root;

  /// Nodes retained in parent-before-descendant order.
  final List<DeclarationNode> _nodes = [];

  /// Immutable view of the constructed declaration nodes.
  List<DeclarationNode> get nodes => List<DeclarationNode>.unmodifiable(_nodes);

  /// Inserts [selection] using [requested]'s lexical semantics.
  ///
  /// Existing structural ancestors are reused instead of
  /// constructing duplicate declaration paths.
  void _insert(RequestedScope requested, ScopeSelection selection) {
    final semantics = requested.path_semantics;
    var node = root;

    final components = semantics.relative_components(
      requested.base,
      selection.path,
    );

    for (final component in components) {
      final parent = node;

      node = parent.children.putIfAbsent(component, () {
        final child = DeclarationNode(
          path: semantics.child(parent.path, component),
          parent: parent,
        );

        _nodes.add(child);
        return child;
      });
    }

    node.declaration = selection.included;
  }
}
