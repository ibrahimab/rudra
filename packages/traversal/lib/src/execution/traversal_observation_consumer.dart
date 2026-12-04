import 'dart:async';

import 'package:rudra_target_contracts/rudra_target_observation.dart';

/// Consumes one filesystem observation incrementally.
///
/// The traversal execution awaits completion before advancing.
/// Consumers may process observations synchronously or
/// asynchronously without requiring an accumulated inventory.
///
/// Consumer failures propagate as execution failures.
typedef TraversalObservationConsumer = FutureOr<void> Function(
  FilesystemObservation observation,
);
