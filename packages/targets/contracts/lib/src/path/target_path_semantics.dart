import '../target_path.dart';

/// Defines lexical filesystem path semantics for a target.
///
/// Implementations interpret paths according to the target's
/// filesystem syntax without performing filesystem I/O.
///
/// Lexical relationships do not establish native filesystem
/// identity or containment.
///
/// Implementations must provide immutable, deterministic
/// semantics throughout their lifetime.
///
/// Use the lexical path semantics of the target whose paths are being compared.
///
/// ```dart
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
///
/// void test_ancestry(TargetPathSemantics semantics) {
///   final components = semantics.relative_components(
///     TargetPath('/workspace'),
///     TargetPath('/workspace/projects/app'),
///   ); // returns: List<String>
///
///   assert(components.length == 2); // expected: true
/// }
/// ```
abstract interface class TargetPathSemantics {
  /// Stable identifier of the implemented lexical semantics.
  String get identifier;

  /// Returns immutable components of an absolute [path].
  ///
  /// Throws [ArgumentError] when the path contains unsupported
  /// or ambiguous syntax.
  List<String> components(TargetPath path);

  /// Validates [name] as one immediate filesystem component.
  ///
  /// Throws [ArgumentError] for invalid names, separators,
  /// traversal components or unsupported encodings.
  void validate_component(String name);

  /// Determines whether [first] and [second] are lexically equal.
  ///
  /// Does not establish native filesystem object identity.
  bool is_same_path(TargetPath first, TargetPath second);

  /// Determines whether [ancestor] strictly contains [descendant].
  ///
  /// A path is not considered its own ancestor.
  bool is_ancestor(TargetPath ancestor, TargetPath descendant);

  /// Returns the components of [path] relative to [base].
  ///
  /// Returns an empty collection when the paths are equivalent.
  ///
  /// Throws [ArgumentError] when [path] is outside [base]
  /// or either path has invalid syntax.
  List<String> relative_components(TargetPath base, TargetPath path);

  /// Constructs the immediate child of [parent] named [name].
  ///
  /// Returns a target-native absolute path.
  ///
  /// Throws [ArgumentError] when either argument is invalid.
  TargetPath child(TargetPath parent, String name);
}
