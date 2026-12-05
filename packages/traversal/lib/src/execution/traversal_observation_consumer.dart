import 'dart:async';

import 'package:rudra_target_contracts/rudra_target_observation.dart';

/// Consumes one filesystem observation incrementally.
///
/// The traversal execution awaits completion before advancing.
/// Consumers may process observations synchronously or
/// asynchronously without requiring an accumulated inventory.
///
/// Consumer failures propagate as execution failures.
///
/// ```dart
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
/// import 'package:rudra_target_contracts/rudra_target_observation.dart';
/// import 'package:rudra_traversal/rudra_traversal.dart';
///
/// Future<void> main() async {
///   final entry = FilesystemEntry(
///     path: TargetPath('/workspace/example.txt'),
///     kind: FilesystemEntryKind.regularFile,
///     metadata: FilesystemMetadata(logical_size_bytes: 4096),
///   ); // returns: FilesystemEntry
///
///   final observation = FilesystemObservation.success(entry);
///   // returns: FilesystemObservation
///   TraversalObservationConsumer count_bytes = (observation) {
///     assert(observation.entry?.metadata.logical_size_bytes == 4096); // expected: true
///   };
///   await count_bytes(observation);
/// }
/// ```
typedef TraversalObservationConsumer = FutureOr<void> Function(
  FilesystemObservation observation,
);
