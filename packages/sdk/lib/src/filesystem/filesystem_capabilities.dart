import 'package:rudra_scope/rudra_scope.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_traversal/rudra_traversal.dart';
import 'package:rudra_tree_shaking/rudra_tree_shaking.dart';

/// Composes authoritative SDK filesystem traversal capabilities.
///
/// Scope composition, tree shaking and traversal remain
/// independently usable capabilities.
///
/// The supplied target determines lexical path semantics and
/// verified native traversal access.
///
/// This composition is intended for authoritative application
/// execution. It does not establish an independent frontend
/// filesystem execution path.
///
/// `target` is the TargetTraversal adapter supplied by composition for the
/// selected filesystem target.
///
/// Example:
/// ```dart
/// final sdk = FilesystemCapabilities(target: target);
///
/// final scope = sdk.scope
///     .compose(base: TargetPath('/workspace'))
///     .include(TargetPath('/workspace/projects'))
///     .exclude(TargetPath('/workspace/projects/cache'))
///     .build(); // returns: RequestedScope
///
/// final effective_scope = sdk.tree_shaking.shake(scope); // returns: EffectiveScope
///
/// final result = await sdk.traversal.traverse(
///   scope: effective_scope,
///   on_observation: (observation) {
///     print(observation.entry?.path.value);
///     // prints: the observed entry’s path, or null for an inspection issue
///   },
/// ); // returns: TraversalResult
///
/// print(result.coverage.is_complete); // prints: whether traversal coverage is complete
/// ```
final class FilesystemCapabilities {
  /// Creates filesystem capabilities for [target].
  ///
  /// The target is borrowed from the authoritative composition
  /// boundary. Each traversal independently owns its acquired
  /// execution resources.
  ///
  /// Construction performs no filesystem operations.
  FilesystemCapabilities({required TargetTraversal target})
    : scope = ScopeComposer(path_semantics: target.path_semantics),
      traversal = FilesystemTraversal(target: target);

  /// Filesystem scope composition capability.
  final ScopeComposer scope;

  /// Pure filesystem tree-shaking capability.
  final TreeShaker tree_shaking = const TreeShaker();

  /// Incremental filesystem traversal capability.
  final FilesystemTraversal traversal;
}
