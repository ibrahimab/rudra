import 'package:rudra_analysis/rudra_analysis.dart';
import 'package:rudra_events/rudra_events.dart';
import 'package:rudra_scope/rudra_scope.dart';
import 'package:rudra_traversal/rudra_traversal.dart';

import '../filesystem/filesystem_capabilities.dart';

/// Traverses [scope] using [filesystem] and ranks the observed regular files.
///
/// [events] supplies optional non-awaiting publication. Any additional
/// [consumers] are required, ordered processors awaited before analysis.
/// The caller owns their lifetimes and may signal [cancellation]. [limit]
/// is a positive candidate bound. Returns traversal coverage independently
/// of the report, which is absent after cancellation. Traversal, consumer
/// and resource failures propagate.
///
/// Example:
/// ```dart
/// // filesystem comes from the authoritative target composition.
/// final scope = filesystem.tree_shaking.shake(
///   filesystem.scope.entire(base: TargetPath('/workspace')),
/// );
/// final result = await analyze_filesystem_scope(filesystem, scope);
/// assert(result.report == null ||
///     result.traversal.status == TraversalStatus.completed);
/// ```
Future<({TraversalResult traversal, AnalysisReport? report})>
analyze_filesystem_scope(
  FilesystemCapabilities filesystem,
  EffectiveScope scope, {
  TraversalCancellation? cancellation,
  EventPublishers? events,
  Iterable<TraversalObservationConsumer> consumers = const [],
  int limit = LargestFilesAnalyzer.default_limit,
}) async {
  final orchestrator = AnalyzerOrchestrator([
    LargestFilesAnalyzer(limit: limit),
  ], before: consumers);
  final traversal = await filesystem.traversal.traverse(
    scope: scope,
    events: events,
    cancellation: cancellation,
    on_observation: orchestrator.collect,
  );

  // Only publish analysis after traversal and its native resources settle.
  return (
    traversal: traversal,
    report: traversal.status == TraversalStatus.completed
        ? orchestrator.finalize()
        : null,
  );
}
