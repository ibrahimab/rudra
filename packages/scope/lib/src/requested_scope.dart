import 'package:rudra_target_contracts/rudra_target_contracts.dart';

import 'scope_selection.dart';

/// Immutable filesystem selection intent within one base.
///
/// Entire-base intent and explicit selection intent are
/// structurally distinct. An explicitly empty scope never
/// becomes an entire-base scope.
///
/// Construction validates lexical relationships but does not
/// inspect the filesystem.
///
/// Example:
/// ```dart
/// import 'package:rudra_scope/rudra_scope.dart';
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
///
/// void main() {
///   final scope = RequestedScope.explicit(
///     base: TargetPath('/workspace'),
///     path_semantics: const PosixTargetPathSemantics(),
///     selections: [
///       ScopeSelection.include(TargetPath('/workspace/projects')),
///       ScopeSelection.exclude(TargetPath('/workspace/projects/cache')),
///     ],
///   ); // returns: RequestedScope
/// }
/// ```
final class RequestedScope {
  /// Creates an entire-base selection.
  ///
  /// [base] identifies the requested filesystem boundary.
  /// [path_semantics] interprets target-native lexical paths.
  ///
  /// Throws [ArgumentError] when the base syntax is invalid.
  factory RequestedScope.entire({
    required TargetPath base,
    required TargetPathSemantics path_semantics,
  }) {
    path_semantics.components(base);

    return RequestedScope._(
      base: base,
      path_semantics: path_semantics,
      includes_entire_base: true,
      selections: const [],
    );
  }

  /// Creates an explicitly selected filesystem scope.
  ///
  /// [base] identifies the requested filesystem boundary.
  /// [path_semantics] determines lexical containment.
  /// [selections] supplies explicit inclusion and exclusion intent.
  ///
  /// Identical duplicate declarations are coalesced.
  ///
  /// Throws [ArgumentError] for conflicting declarations at the
  /// same lexical path, invalid syntax or paths outside the base.
  ///
  /// An empty collection includes nothing.
  factory RequestedScope.explicit({
    required TargetPath base,
    required TargetPathSemantics path_semantics,
    required Iterable<ScopeSelection> selections,
  }) {
    path_semantics.components(base);

    return RequestedScope._(
      base: base,
      path_semantics: path_semantics,
      includes_entire_base: false,
      selections: _validate_selections(base, path_semantics, selections),
    );
  }

  /// Retains previously validated immutable scope data.
  const RequestedScope._({
    required this.base,
    required this.path_semantics,
    required this.includes_entire_base,
    required this.selections,
  });

  /// Requested absolute filesystem base.
  final TargetPath base;

  /// Target-native lexical path semantics.
  final TargetPathSemantics path_semantics;

  /// Whether the entire base was selected without declarations.
  final bool includes_entire_base;

  /// Immutable original selection declarations.
  final List<ScopeSelection> selections;

  /// Validates and defensively copies explicit declarations.
  ///
  /// [base] and [semantics] establish lexical containment.
  /// [selections] contains the original declaration collection.
  ///
  /// Conflicting declarations are rejected rather than resolved
  /// according to insertion order.
  static List<ScopeSelection> _validate_selections(
    TargetPath base,
    TargetPathSemantics semantics,
    Iterable<ScopeSelection> selections,
  ) {
    final unique = <String, ScopeSelection>{};

    for (final selection in selections) {
      final components = semantics.relative_components(base, selection.path);

      // NUL cannot occur within a valid filesystem component.
      final key = components.join('\u0000');
      final previous = unique[key];

      if (previous != null && previous.included != selection.included) {
        throw ArgumentError.value(
          selection.path.value,
          'selections',
          'Conflicting declarations at the same path.',
        );
      }

      unique.putIfAbsent(key, () => selection);
    }

    return List<ScopeSelection>.unmodifiable(unique.values);
  }
}
