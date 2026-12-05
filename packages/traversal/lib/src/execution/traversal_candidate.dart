/// Identifies one immediate child considered during traversal.
///
/// A candidate originates either from an explicit effective
/// selection or incremental native enumeration.
///
/// It contains no inspected metadata or native resources.
///
/// Example
///
/// Validate one observed child against its immediate parent and the effective
/// selection before opening or consuming it.
final class TraversalCandidate {
  /// Creates a candidate discovered through explicit selection.
  ///
  /// [name] identifies one immediate filesystem component.
  const TraversalCandidate.selected(this.name) : is_explicit = true;

  /// Creates a candidate discovered through directory enumeration.
  ///
  /// [name] identifies one immediate filesystem component.
  const TraversalCandidate.discovered(this.name) : is_explicit = false;

  /// Immediate child name.
  final String name;

  /// Whether the candidate originated from explicit selection.
  final bool is_explicit;
}
