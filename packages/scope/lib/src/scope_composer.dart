import 'package:rudra_target_contracts/rudra_target_contracts.dart';

import 'requested_scope.dart';
import 'scope_builder.dart';

/// Provides filesystem scope composition for one path policy.
///
/// The composer retains no mutable selection state. Every
/// composition produces an independent builder or scope.
///
/// Example:
/// ```dart
/// import 'package:rudra_scope/rudra_scope.dart';
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
///
/// void main() {
///   const composer = ScopeComposer(path_semantics: PosixTargetPathSemantics());
///   // returns: ScopeComposer
///
///   final scope = composer
///       .compose(base: TargetPath('/workspace'))
///       .include(TargetPath('/workspace/projects'))
///       .build(); // returns: RequestedScope
/// }
/// ```
final class ScopeComposer {
  /// Creates a scope composition capability.
  ///
  /// [path_semantics] determines lexical target relationships.
  /// Construction performs no filesystem operations.
  const ScopeComposer({required this.path_semantics});

  /// Target-native semantics used by composed scopes.
  final TargetPathSemantics path_semantics;

  /// Creates an independent explicit selection builder.
  ///
  /// [base] identifies the requested absolute filesystem base.
  ///
  /// Throws [ArgumentError] when the base syntax is invalid.
  ScopeBuilder compose({required TargetPath base}) {
    return ScopeBuilder(base: base, path_semantics: path_semantics);
  }

  /// Creates an immutable entire-base selection.
  ///
  /// [base] identifies the absolute requested filesystem scope.
  ///
  /// Throws [ArgumentError] when the base syntax is invalid.
  RequestedScope entire({required TargetPath base}) {
    return RequestedScope.entire(base: base, path_semantics: path_semantics);
  }
}
