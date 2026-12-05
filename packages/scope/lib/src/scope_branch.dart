/// Effective selection state of a filesystem branch.
///
/// ```dart
/// import 'package:rudra_scope/rudra_scope.dart';
///
/// void main() {
///   final branch = ScopeBranch(included: false); // returns: ScopeBranch
///   assert(branch.state == ScopeSelectionState.excluded); // expected: true
/// }
/// ```
enum ScopeSelectionState {
  /// The entry inherits or declares inclusion.
  included,

  /// Neither the entry nor any descendant is selected.
  excluded,

  /// Only explicitly re-included descendants are selected.
  partiallySelected,
}

/// Immutable branch of an effective filesystem selection.
///
/// A branch contains selection transitions and the structural
/// ancestors required to reach those transitions.
///
/// Unspecified descendants inherit the branch's inclusion.
///
/// Example:
/// ```dart
/// import 'package:rudra_scope/rudra_scope.dart';
///
/// void main() {
///   final branch = ScopeBranch(
///     included: false,
///     children: {'app': ScopeBranch(included: true, explicitly_included: true)},
///   ); // returns: ScopeBranch
///
///   assert(branch.state == ScopeSelectionState.partiallySelected); // expected: true
/// }
/// ```
final class ScopeBranch {
  /// Creates an immutable effective selection branch.
  ///
  /// [included] determines selection of the entry itself.
  /// [explicitly_included] identifies a transition from
  /// exclusion to inclusion.
  /// [children] contains sparse immediate descendant branches.
  ///
  /// Throws [ArgumentError] for contradictory inclusion flags.
  ScopeBranch({
    required this.included,
    this.explicitly_included = false,
    Map<String, ScopeBranch> children = const {},
  }) : children = Map<String, ScopeBranch>.unmodifiable(children),
       has_selected_descendant = children.values.any(
         (child) => child.requires_explicit_visit,
       ) {
    if (explicitly_included && !included) {
      throw ArgumentError(
        'An explicit inclusion cannot describe an excluded branch.',
      );
    }
  }

  /// Shared inherited inclusion without further declarations.
  static final _included = ScopeBranch(included: true);

  /// Shared inherited exclusion without further declarations.
  static final _excluded = ScopeBranch(included: false);

  /// Whether the entry itself is selected.
  final bool included;

  /// Whether this branch introduces an inclusion transition.
  final bool explicitly_included;

  /// Immutable immediate branches containing selection transitions.
  final Map<String, ScopeBranch> children;

  /// Whether an explicitly selected descendant must be reached.
  final bool has_selected_descendant;

  /// Whether this branch requires a direct visit.
  ///
  /// This remains true for ancestors needed to reach an
  /// explicitly re-included descendant.
  bool get requires_explicit_visit =>
      explicitly_included || has_selected_descendant;

  /// Whether the branch contains any selected scope.
  bool get has_inclusion => included || has_selected_descendant;

  /// Effective selection state of the branch.
  ScopeSelectionState get state {
    if (included) {
      return ScopeSelectionState.included;
    }

    return has_selected_descendant
        ? ScopeSelectionState.partiallySelected
        : ScopeSelectionState.excluded;
  }

  /// Resolves the immediate child identified by [name].
  ///
  /// Returns its explicit branch when present, otherwise the
  /// inherited inclusion or exclusion.
  ///
  /// Does not discover actual filesystem entries.
  ScopeBranch child(String name) {
    return children[name] ?? (included ? _included : _excluded);
  }
}
