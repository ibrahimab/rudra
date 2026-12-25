import 'package:rudra_telemetry/rudra_telemetry.dart';

import 'prune_models.dart';

/// Immutable observed revision of an existing pruning execution.
final class TelemetryPruneResult implements TelemetryRecord {
  /// Retains the immutable [execution] returned by the gatekeeper.
  const TelemetryPruneResult(this.execution);

  /// Durable outcome evidence associated with this revision.
  final PruneExecution execution;
}

/// Registers the prune result projection in [registration].
void register_prune_telemetry(TelemetryRegistration registration) {
  registration.add(
    TelemetryMapper<PruneExecution, TelemetryPruneResult>(
      'rudra.prune.result',
      (execution) => [TelemetryPruneResult(execution)],
      exact_output: true,
    ),
  );
}
