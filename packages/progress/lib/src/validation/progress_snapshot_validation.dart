import 'package:rudra_validation/rudra_validation.dart';

import '../sampling/execution_progress_snapshot.dart';
import 'progress_counter_validator.dart';
import 'progress_identity_validator.dart';
import 'progress_logical_size_validator.dart';
import 'progress_observation_path_validator.dart';
import 'progress_sample_validator.dart';
import 'progress_timing_validator.dart';

/// Mandatory validation composition for execution progress snapshots.
///
/// This feature owns its invariant registration. Consumers cannot replace
/// or omit validators when constructing authoritative snapshots.
///
/// Additional invariants are introduced by registering independent
/// validators without changing the generic validation infrastructure.
final ValidatorRegistry<ExecutionProgressSnapshot>
progress_snapshot_validation = ValidatorRegistry([
  const ProgressIdentityValidator(),
  const ProgressCounterValidator(),
  const ProgressLogicalSizeValidator(),
  const ProgressTimingValidator(),
  const ProgressSampleValidator(),
  const ProgressObservationPathValidator(),
]);
