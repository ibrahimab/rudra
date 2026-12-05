import '../../validation/validation.dart';

import '../sampling/execution_telemetry_snapshot.dart';

import 'telemetry_counter_validator.dart';
import 'telemetry_identity_validator.dart';
import 'telemetry_logical_size_validator.dart';
import 'telemetry_observation_path_validator.dart';
import 'telemetry_sample_validator.dart';
import 'telemetry_timing_validator.dart';

/// Mandatory validation composition for execution telemetry snapshots.
///
/// This feature owns its invariant registration. Consumers cannot replace
/// or omit validators when constructing authoritative snapshots.
///
/// Additional invariants are introduced by registering independent
/// validators without changing the generic validation infrastructure.
final ValidatorRegistry<ExecutionTelemetrySnapshot>
telemetry_snapshot_validation = ValidatorRegistry([
  const TelemetryIdentityValidator(),
  const TelemetryCounterValidator(),
  const TelemetryLogicalSizeValidator(),
  const TelemetryTimingValidator(),
  const TelemetrySampleValidator(),
  const TelemetryObservationPathValidator(),
]);
