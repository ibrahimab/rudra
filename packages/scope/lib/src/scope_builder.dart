import 'package:rudra_target_contracts/rudra_target_contracts.dart';

import 'requested_scope.dart';
import 'scope_selection.dart';

/// Composes explicit filesystem selection declarations.
///
/// The builder is mutable. Each call to [build] produces an
/// independent immutable scope snapshot.
///
/// A builder without declarations produces an explicitly
/// empty selection.
///
/// Example:
/// ```dart
/// import 'package:rudra_scope/rudra_scope.dart';
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
///
/// void main() {
///   final scope =
///       ScopeBuilder(
///             base: TargetPath('/workspace'),
///             path_semantics: const PosixTargetPathSemantics(),
///           )
///           .include(TargetPath('/workspace/projects'))
///           .exclude(TargetPath('/workspace/projects/cache'))
///           .build(); // returns: RequestedScope
/// }
/// ```
final class ScopeBuilder {
  /// Creates an empty explicit scope builder.
  ///
  /// [base] establishes the lexical selection boundary.
  /// [path_semantics] interprets target-native paths.
  ///
  /// Throws [ArgumentError] when the base syntax is invalid.
  ScopeBuilder({required this.base, required this.path_semantics}) {
    path_semantics.components(base);
  }

  /// Base within which selections may be composed.
  final TargetPath base;

  /// Lexical semantics used for selection validation.
  final TargetPathSemantics path_semantics;

  /// Mutable declarations owned by this composition operation.
  final List<ScopeSelection> _selections = [];

  /// Adds an explicit inclusion of [path].
  ///
  /// Returns this builder for continued composition.
  /// Complete declaration validation occurs during [build].
  ScopeBuilder include(TargetPath path) {
    _selections.add(ScopeSelection.include(path));
    return this;
  }

  /// Adds an explicit exclusion of [path].
  ///
  /// Returns this builder for continued composition.
  /// Complete declaration validation occurs during [build].
  ScopeBuilder exclude(TargetPath path) {
    _selections.add(ScopeSelection.exclude(path));
    return this;
  }

  /// Returns an immutable snapshot of the current selection.
  ///
  /// Throws [ArgumentError] for conflicting, invalid or
  /// out-of-scope declarations.
  ///
  /// Subsequent builder changes do not modify returned scopes.
  RequestedScope build() {
    return RequestedScope.explicit(
      base: base,
      path_semantics: path_semantics,
      selections: _selections,
    );
  }
}
