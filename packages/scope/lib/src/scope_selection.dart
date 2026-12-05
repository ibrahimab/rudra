import 'package:rudra_target_contracts/rudra_target_contracts.dart';

/// Represents one explicit filesystem selection declaration.
///
/// A declaration describes selection intent rather than an
/// observed filesystem object.
///
/// Example:
/// ```dart
/// import 'package:rudra_scope/rudra_scope.dart';
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
///
/// void main() {
///   final selection = ScopeSelection.exclude(TargetPath('/workspace/cache'));
///   // returns: ScopeSelection
///
///   assert(!selection.included); // expected: true
/// }
/// ```
final class ScopeSelection {
  /// Creates an explicit inclusion of [path].
  ///
  /// Descendants inherit inclusion unless another applicable
  /// declaration changes their selection state.
  const ScopeSelection.include(this.path) : included = true;

  /// Creates an explicit exclusion of [path].
  ///
  /// A more specific descendant declaration may re-include
  /// a branch within the excluded scope.
  const ScopeSelection.exclude(this.path) : included = false;

  /// Target-native path affected by the declaration.
  final TargetPath path;

  /// Whether this declaration includes its filesystem scope.
  final bool included;
}
