import 'package:rudra_telemetry/rudra_telemetry.dart';

import 'sampling/execution_telemetry_snapshot.dart';

/// One original Epic 8C sample, observed at authoritative publication.
final class TelemetryExecutionSample implements TelemetryRecord {
  /// Retains the validated immutable [snapshot] from the existing sampler.
  const TelemetryExecutionSample(this.snapshot);

  /// Monotonic interval and cumulative execution measurements.
  final ExecutionTelemetrySnapshot snapshot;
}

/// Adds sampled execution measurements to [registration].
void register_execution_telemetry(TelemetryRegistration registration) {
  registration.add(
    TelemetryMapper<ExecutionTelemetrySnapshot, TelemetryExecutionSample>(
      'rudra.execution.sample',
      (snapshot) => [TelemetryExecutionSample(snapshot)],
      exact_output: true,
    ),
  );
}
