import 'package:rudra_scope/rudra_scope.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';

import 'execution/traversal_cancellation.dart';
import 'execution/traversal_execution.dart';
import 'execution/traversal_observation_consumer.dart';
import 'execution/traversal_result.dart';
import 'policies/traversal_policy.dart';

/// Provides incremental scope-guided filesystem traversal.
///
/// Each invocation owns independent traversal execution state.
/// The configured target supplies verified native resources.
///
/// This capability is independent of scan jobs, workflows,
/// analytical operations and frontend state.
///
/// Supply a traversal adapter for the bound target and an effective scope
/// produced by running TreeShaker with that target’s path semantics.
///
/// ```dart
/// import 'package:rudra_scope/rudra_scope.dart';
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
/// import 'package:rudra_traversal/rudra_traversal.dart';
///
/// Future<void> main() async {
///   Future<void> run_traversal(
///     TargetTraversal target,
///     EffectiveScope effective_scope,
///   ) async {
///     final traversal = FilesystemTraversal(target: target); // returns: FilesystemTraversal
///
///     final result = await traversal.traverse(
///       scope: effective_scope,
///       on_observation: (observation) {
///         print(observation.entry?.path.value);
///         // prints: the observed entry’s path or null for an issue
///       },
///     ); // returns: TraversalResult
///
///     print(result.coverage.is_complete);
///     // prints: whether the traversal achieved complete coverage
///   }
/// }
/// ```
final class FilesystemTraversal {
  /// Creates a filesystem traversal capability.
  ///
  /// [target] supplies the configured native traversal capability.
  /// Its lifetime remains with the composition owner.
  ///
  /// Construction performs no filesystem operations.
  const FilesystemTraversal({required this.target});

  /// Configured portable target traversal capability.
  final TargetTraversal target;

  /// Traverses the supplied effective [scope].
  ///
  /// [on_observation] consumes observations incrementally.
  /// [policy] optionally supplies traversal configuration.
  /// [cancellation] optionally supplies a cooperative signal.
  ///
  /// Returns a terminal result after confirmed resource release.
  ///
  /// Throws [ArgumentError] when scope and target path semantics
  /// do not match.
  ///
  /// Native establishment failures, consumer failures and
  /// unconfirmed resource disposal propagate.
  Future<TraversalResult> traverse({
    required EffectiveScope scope,
    required TraversalObservationConsumer on_observation,
    TraversalPolicy? policy,
    TraversalCancellation? cancellation,
  }) {
    if (scope.path_semantics.identifier != target.path_semantics.identifier) {
      throw ArgumentError('Scope and target path semantics do not match.');
    }

    return TraversalExecution(
      target: target,
      scope: scope,
      policy: policy ?? TraversalPolicy(),
      cancellation: cancellation ?? TraversalCancellation(),
      on_observation: on_observation,
    ).run();
  }
}
