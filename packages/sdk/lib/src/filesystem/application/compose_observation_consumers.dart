import 'package:rudra_target_contracts/rudra_target_observation.dart';
import 'package:rudra_telemetry/rudra_telemetry.dart';
import 'package:rudra_traversal/rudra_traversal.dart';

/// Freezes required [consumers] in processing order. Each asynchronous step
/// must complete before traversal advances. Failure terminates collection.
/// Use event subscriptions for optional work.
///
/// ```dart
/// final consume = compose_observation_consumers([validate, process]);
/// await consume(observation);
/// ```
TraversalObservationConsumer compose_observation_consumers(
  Iterable<TraversalObservationConsumer> consumers,
) => RequiredCollection<FilesystemObservation>(consumers).collect;
