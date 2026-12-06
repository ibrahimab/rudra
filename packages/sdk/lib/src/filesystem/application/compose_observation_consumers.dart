import 'dart:async';

import 'package:rudra_target_contracts/rudra_target_observation.dart';
import 'package:rudra_traversal/rudra_traversal.dart';

/// Composes independent consumers of incremental filesystem observations.
///
/// Consumers receive each observation in explicit composition order.
/// Synchronous consumption does not introduce asynchronous suspension.
/// Asynchronous consumption completes before the next consumer is invoked.
///
/// The composition borrows its consumers. Their ownership, finalization,
/// cancellation and disposal remain with their respective execution owners.
///
/// Example:
/// ```dart
/// final source = TelemetrySource();
/// try {
///   final telemetry = source.begin(); // returns: ExecutionTelemetry
///   final analyzer = AnalyzerOrchestrator([LargestFilesAnalyzer(limit: 1)]);
///   final consume = compose_observation_consumers([
///     telemetry.consume,
///     analyzer.analyze,
///   ]); // returns: FutureOr<void> Function(FilesystemObservation)
///   final observation = FilesystemObservation.success(FilesystemEntry(
///     path: TargetPath('/workspace/example.txt'),
///     kind: FilesystemEntryKind.regularFile,
///     metadata: FilesystemMetadata(logical_size_bytes: 4096),
///   ));
///   await consume(observation);
///   telemetry.finish(ExecutionTelemetryStatus.completed);
///   assert(source.current.execution!.regular_files == 1);
///   assert(analyzer.finalize().artifacts.length == 1);
/// } finally {
///   await source.close();
/// }
/// ```
TraversalObservationConsumer compose_observation_consumers(
  Iterable<TraversalObservationConsumer> consumers,
) {
  final composition = List<TraversalObservationConsumer>.unmodifiable(
    consumers,
  );

  // Keep the synchronous fast path when every consumer completes immediately.
  return (observation) {
    for (var index = 0; index < composition.length; index++) {
      final completion = composition[index](observation);

      if (completion is Future<void>) {
        return _resume_consumption(
          composition,
          observation,
          completion,
          index + 1,
        );
      }
    }
  };
}

/// Resumes sequential consumption after an asynchronous consumer.
///
/// [consumers] contains the immutable consumer composition.
/// [observation] is the currently delivered observation.
/// [pending] represents the outstanding consumption.
/// [next_index] identifies the next consumer to invoke.
///
/// Returns a future representing completion of all remaining consumers.
/// Failures propagate unchanged and prevent subsequent delivery.
Future<void> _resume_consumption(
  List<TraversalObservationConsumer> consumers,
  FilesystemObservation observation,
  Future<void> pending,
  int next_index,
) async {
  await pending;

  for (var index = next_index; index < consumers.length; index++) {
    final completion = consumers[index](observation);

    if (completion is Future<void>) {
      await completion;
    }
  }
}
