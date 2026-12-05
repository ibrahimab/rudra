import 'dart:collection';

import 'package:rudra_scope/rudra_scope.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';

/// Operation-local node in a filesystem declaration hierarchy.
///
/// Represents lexical selection structure, not an actual
/// filesystem object.
///
/// Example:
/// ```dart
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
/// import 'package:rudra_tree_shaking/src/declaration_node.dart';
///
/// void main() {
///   final node = DeclarationNode(path: TargetPath('/workspace')); // returns: DeclarationNode
///
///   node.declaration = true;
/// }
/// ```
final class DeclarationNode {
  /// Creates a declaration node for [path].
  ///
  /// [parent] identifies its immediate lexical ancestor,
  /// when the node is not the base.
  DeclarationNode({required this.path, this.parent});

  /// Lexical path represented by this declaration node.
  final TargetPath path;

  /// Immediate parent within the declaration hierarchy.
  final DeclarationNode? parent;

  /// Child declarations in deterministic component order.
  final SplayTreeMap<String, DeclarationNode> children =
      SplayTreeMap<String, DeclarationNode>();

  /// Explicit selection declaration, when present.
  bool? declaration;

  /// Selection resolved from the declaration and its ancestry.
  late bool included;

  /// Immutable branch produced during hierarchy reduction.
  late ScopeBranch effective;

  /// Selection inherited from the immediate parent.
  ///
  /// The base inherits exclusion unless explicitly included.
  bool get inherited => parent?.included ?? false;

  /// Whether this node changes its inherited selection.
  bool get changes_selection => included != inherited;
}
